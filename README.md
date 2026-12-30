# Buick Link iOS

Buick Link is an iPhone companion app prototype for transferring APK files over a local Wi-Fi network to a compatible vehicle head unit.

## Current scope

- Select an APK file on iPhone.
- Serve the selected file over a local HTTP connection while the app is running in the foreground.
- Provide a tokenized download URL and request logs.
- Support HTTP range requests for clients that download files in chunks.

## Important limitations

- This project does not bypass vehicle security, app-signature checks, HTTPS protections, or GM authentication controls.
- DNS interception is not included in this initial build. iOS DNS proxy / Network Extension features require Apple entitlements and provisioning support; free sideloading may not provide them.
- This repository does not yet contain a signed IPA. A successful simulator build is not an installable iPhone package.

## Build status

Source code and build workflow are being prepared. Do not treat the app as tested until a real build and device test have completed.