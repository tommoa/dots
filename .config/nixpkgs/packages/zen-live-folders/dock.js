// Run with osascript -l JavaScript. Launch Services resolves Home Manager
// symlinks, so the Dock's bookmark can point at an earlier Nix generation.
ObjC.import("Foundation");

function run([appPath, bundleId]) {
  const target = $.NSURL.fileURLWithPathIsDirectory(appPath, true);
  const prefs = $.NSUserDefaults.alloc.initWithSuiteName("com.apple.dock");
  const apps = prefs.arrayForKey("persistent-apps").mutableCopy;
  for (let i = 0; i < apps.count; i++) {
    const tile = apps.objectAtIndex(i).mutableCopy;
    const data = tile.objectForKey("tile-data").mutableCopy;
    const id = ObjC.unwrap(data.objectForKey("bundle-identifier"));
    if (id !== "app.zen-browser.zen" && id !== bundleId) continue;
    const file = data.objectForKey("file-data").mutableCopy;
    const old = ObjC.unwrap(file.objectForKey("_CFURLString"));
    if (old === ObjC.unwrap(target.absoluteString)) return;
    if (!old?.startsWith("file:///nix/store/") || !old.endsWith("/Zen%20Browser%20(Beta).app/")) continue;

    file.setObjectForKey(target.absoluteString, "_CFURLString");
    data.setObjectForKey(file, "file-data");
    data.setObjectForKey(bundleId, "bundle-identifier");
    data.removeObjectForKey("book");
    tile.setObjectForKey(data, "tile-data");
    apps.replaceObjectAtIndexWithObject(i, tile);
    prefs.setObjectForKey(apps, "persistent-apps");
    if (!prefs.synchronize) throw new Error("Cannot save the Zen Dock shortcut");
    return "updated";
  }
}
