# Boot and rollback on webOS 26

**Install boot hook** opts in to activation at cold boot. It requires the rooted Homebrew Channel startup script at `/var/lib/webosbrew/startup.sh`. The app installs `/var/lib/webosbrew/init.d/90-lg-dts-webos26` as a link to a private, root-owned copy of the verified payload at `/var/lib/lg-dts-webos26/payload`.

The hook starts a background worker when the app is installed. It waits up to 45 seconds for the LG audio driver, then makes one guarded activation attempt. The current boot log is `/run/lg-dts-webos26/boot.log`. **Deactivate** unloads the current session. **Remove boot hook** removes the link and its saved payload. To refresh the saved payload after updating the app, remove and reinstall the hook.

## Rollback

Select **Remove boot hook** and **Deactivate** before uninstalling the app. Switch HDMI away and back to renegotiate the current stream if needed.

For SSH recovery on the TV, use the app's controller. If the app was already uninstalled and the boot payload remains, deactivate with the saved controller before removing the hook, which deletes that copy. If neither copy is available, see the [standalone controls](../tools/webos26/README.md#standalone-controls).

```sh
control=/media/developer/apps/usr/palm/applications/io.github.sirulex.lgdtspassthrough/payload/control.sh
if [ -r "$control" ]; then
    sh "$control" remove-boot
    sh "$control" deactivate
else
    control=/var/lib/lg-dts-webos26/payload/control.sh
    sh "$control" deactivate
    sh "$control" remove-boot
fi
```

App boot and rollback paths have mocked coverage. Cold boot on the TV remains unverified.
