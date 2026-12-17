Quality & Compliance Review
19 Nov 2026
Present: Kenji, Elena, Sam, Aisha, Oliver

1. EVT2 board connector fault
Elena reported that 7 of the 50 EVT2 control boards from Brightway have a misaligned motor connector, which causes intermittent dropouts under vibration. Brightway has offered a re-run in 5 weeks at their cost. The alternative is reworking the 7 boards in-house: about 2 days of Jonah's time and no schedule risk. Aisha pointed out that waiting 5 weeks would push the pilot build into February.
Decision: rework the 7 faulty EVT2 boards in-house rather than wait for a Brightway re-run. Ask Brightway for a credit note instead.

2. Battery shipping paperwork
Northgate flagged that the next Voltcell shipment needs the UN38.3 test summary on file, or it can't go by road freight. We have it for the old pack but not the new 48V one. Priya owns the Voltcell relationship but wasn't here, so Aisha will chase it.

3. Certa EMC pre-scan cost
Certa quoted £6,200 for the January pre-scan. That's over the £5k threshold agreed at Ops Weekly, so it needs Oliver's approval before the PO goes out. Oliver is happy in principle but wants the quote attached to the PO.
Decision: raise a PO for the Certa EMC pre-scan (£6,200). It goes to Oliver for approval with the quote attached, per the PO approval rule.

4. Firmware release process
Sam proposed that every firmware build going onto a pilot robot is tagged and logged with the robot's serial number, so issues can be traced. Kenji agreed and wants it in the technical file for CE.
Decision: every pilot firmware build is tagged in git and logged against the robot serial number.

Actions
- Elena: send Brightway the connector fault report and ask for a credit note, by 26 Nov.
- Jonah: rework the 7 faulty EVT2 boards, by 3 Dec.
- Aisha: get the UN38.3 test summary for the 48V pack from Voltcell, by 28 Nov.
- Kenji: raise the Certa EMC pre-scan PO with the quote attached, by 25 Nov.
- Oliver: approve the Certa PO once raised.
- Sam: write up the firmware tagging and logging process for the technical file, by 10 Dec.
