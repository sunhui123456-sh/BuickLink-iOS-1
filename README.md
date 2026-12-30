# Buick Link / Buick Dashboard

iPhone companion prototype for the 2024 Buick Envision Plus project.

## Current iPhone prototype

- Dashboard tab with Sport, Technology, and Classic concept-cluster previews.
- Existing local Wi-Fi file transfer tab is retained.
- Vehicle profile notes the reported HF3 head-unit version.

## Important status

The dashboard screen currently changes only the preview rendered inside the iPhone app. It does **not** change the physical instrument cluster.

Actual cluster theme control depends on a verified, supported interface between the head unit and the instrument cluster. No CAN-bus commands, firmware flashing, security bypass, or undocumented vehicle-control writes are included.

The next engineering stage is to validate the vehicle's factory display modes and documented/authorized interfaces, then design a separate compatible head-unit component if the platform permits it.

## Build status

GitHub Actions must complete successfully before treating the source as build-tested. A simulator build is not a signed, installable iPhone IPA.
