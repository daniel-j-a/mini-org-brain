Hardware / Firmware Sync
Wed 22 October 2026
Attendees: Marcus Lindqvist, Elena Petrova, Sam Whitfield, Jonah Clarke, Kenji Watanabe

Vision
Marcus shared results from the camera bake-off. The Optiview OV-3 stereo camera beat our current module on depth accuracy at 30–60 cm, which is the range that matters for picking. It's about £180 more per unit. Everyone agreed it's worth it, because depth errors are behind most of our bruised-fruit failures.
→ Decision: move the gen-2 picking head to the Optiview OV-3 stereo camera.

Motor controllers / firmware
Following the 8 Oct supply chain decision to dual-source controllers, Sam's team needs to support both Kalter (proprietary protocol) and Ostra (CANopen). Sam estimates 4–5 weeks for a clean motor-control abstraction layer. Elena noted the Ostra samples should arrive early November, so firmware can test on real hardware.

Open question from Sam: can the Ostra controller hold our 1 kHz control loop over CANopen? If it can't, the abstraction alone won't fix it.

EVT2
Hardware freeze for EVT2 confirmed for 27 November. After that, anything new goes into DVT.
→ Decision: EVT2 hardware design freeze on 27 Nov 2026.

Compliance
Kenji reminded everyone that we need an EMC pre-compliance session before the EVT2 freeze. Otherwise we risk finding emissions problems after the boards are locked. Certa Compliance Labs has slots, but they book up 3–4 weeks out.

Actions
- Sam: build the motor-control abstraction layer supporting both Kalter and Ostra controllers. Target 18 Dec.
- Kenji: book the EMC pre-compliance test day with Certa and get the PO approved. Due 6 Nov.
- Jonah: send gripper v4 drawings to Gripworks for prototype quote, by 10 Dec.
- Elena: update the EVT2 BOM with the OV-3 camera and mounting changes, by 2 Dec.
