// Run in the user's Launch Services session during Home Manager activation.
ObjC.import("AppKit");
ObjC.import("CoreServices");

function run([appPath, bundleId]) {
  const workspace = $.NSWorkspace.sharedWorkspace;
  const target = $.NSURL.fileURLWithPathIsDirectory(appPath, true);
  if (ObjC.unwrap($.NSBundle.bundleWithURL(target).bundleIdentifier) !== bundleId ||
      $.LSRegisterURL(target, true) !== 0) {
    throw new Error("Cannot register the Zen launcher");
  }

  // Nix generations share an ID and macOS can prefer an older store path.
  const apps = workspace.URLsForApplicationsWithBundleIdentifier(bundleId);
  for (let i = 0; i < apps.count; i++) {
    const path = ObjC.unwrap(apps.objectAtIndex(i).path);
    if (path === appPath || !/^\/nix\/store\/[a-z0-9]+-zen-reviewboard\/Applications\/[^/]+\.app$/.test(path)) continue;
    const task = $.NSTask.launchedTaskWithLaunchPathArguments(
      "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
      ["-u", path]
    );
    task.waitUntilExit;
    if (task.terminationStatus !== 0) console.log("Could not unregister " + path);
  }

  // Only migrate schemes already handled by Zen. macOS may ask the user
  // to approve switching to the launcher's separate bundle identifier.
  for (const scheme of ["https", "http"]) {
    const url = $.NSURL.URLWithString(scheme + "://example.org/");
    const current = workspace.URLForApplicationToOpenURL(url);
    if (ObjC.unwrap($.NSBundle.bundleWithURL(current).bundleIdentifier) !== "app.zen-browser.zen") continue;
    const status = $.LSSetDefaultHandlerForURLScheme($(scheme), $(bundleId));
    if (status !== 0) console.log("Could not set Zen as the " + scheme + " handler (" + status + ")");
  }
}
