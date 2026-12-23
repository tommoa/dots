"""Package Zen's browser resources and trusted startup scripts for Gecko -app."""

import json
import shutil
import struct
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile, ZipInfo


def copy_as_zip(source, target):
    # Mozilla's optimized JAR puts the ZIP directory at byte 4 and repeats
    # its end record at EOF. zipfile expects the directory just before EOF.
    # Mirror it there in a temporary copy, retaining all local entry offsets.
    with source.open("rb") as jar:
        shutil.copyfileobj(jar, target)
        jar.seek(0)
        if jar.read(8)[4:] != b"PK\x01\x02":
            return  # Standard ZIP.
        jar.seek(-22, 2)
        footer = jar.read(22)
        size, offset, comment = struct.unpack_from("<IIH", footer, 12)
        if footer[:4] != b"PK\x05\x06" or offset != 4 or comment:
            raise ValueError("Unexpected optimized omni.ja format")
        jar.seek(offset)
        directory = jar.read(size)
        if jar.read(22) != footer:
            raise ValueError("Inconsistent omni.ja directory")
        target.seek(-22, 2)
        new_offset = target.tell()
        target.write(directory)
        target.write(footer[:16] + struct.pack("<I", new_offset) + footer[20:])


def pack(source, output, scripts):
    # This category runs before Zen restores saved Live Folders.
    manifest = (
        b"\nresource zen-providers ./\n"
        b"category browser-before-ui-startup resource://zen-providers/providers.sys.mjs Providers.init\n"
    )
    body = "\n;\n".join(script.read_text(encoding="utf-8") for script in scripts)
    startup = "export const Providers = { init() {\n" + body + "\n} };\n"
    with tempfile.TemporaryFile() as normalized:
        copy_as_zip(source, normalized)
        with ZipFile(normalized) as original, ZipFile(output, "w") as result:
            original.getinfo("chrome.manifest")
            if "providers.sys.mjs" in original.namelist():
                raise ValueError("Provider module would replace a bundled file")
            for entry in original.infolist():
                data = original.read(entry)
                if entry.filename == "chrome.manifest":
                    data += manifest
                result.writestr(entry, data)
            result.writestr(ZipInfo("providers.sys.mjs"), startup)
            # Limit sandbox access to this immutable output and this launch.
            # A default preference leaves the user's ordinary profile untouched.
            result.writestr(
                ZipInfo("defaults/preferences/zen-reviewboard.js"),
                f'pref("security.sandbox.content.mac.testing_read_path1", {json.dumps(str(output.parent))});\n',
            )


if __name__ == "__main__":
    source, output, *scripts = map(Path, sys.argv[1:])
    pack(source, output, scripts)
