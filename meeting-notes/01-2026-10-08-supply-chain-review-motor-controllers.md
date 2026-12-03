Supply Chain Review: Motor Controllers
Date: Thursday 8 October 2026
Attendees: Hannah Okafor, Priya Raman, Tomás Reyes, Aisha Bello, Elena Petrova, Oliver Brandt

Context
Kalter Drives is still our only source for the MC-48 motor controller. Their lead time has crept up from 10 to 16 weeks. Each Picker One needs 6 controllers, so a single late Kalter shipment would stop the spring build for the Hollins Farm pilot. Tomás has been talking to Ostra Motion in Poland. Their OM-50 controller is pin-compatible on power and uses CAN. The difference is that it speaks CANopen and not Kalter's proprietary protocol.

Discussion
- Hannah: a single source for the part that literally makes the robot move is the biggest risk in the 2027 plan, and she doesn't want to go into the pilot with it.
- Oliver: Ostra's unit price is about 8% higher at our volumes. He's fine with that as insurance, but wants the extra cost visible in the 2027 budget.
- Elena: we'd need a qualification run with thermal, vibration and a 500-hour soak before Ostra parts go in a customer robot. Firmware will need a protocol abstraction layer, and Sam's team should scope it.
- Tomás has already raised PO-26-0108 for 20 OM-50 sample units, due in about 3 weeks.

Decisions
1. We will dual-source motor controllers. Ostra Motion will be qualified as a second supplier alongside Kalter Drives, with a target of 30% of controller volume going to Ostra from Q2 2027. Rationale: Kalter's 16-week lead time and single-source risk ahead of the pilot ramp. A price premium of up to about 8% is acceptable.
2. Voltcell stays our sole battery pack supplier for 2027. Their quality has been fine, and a second battery source isn't worth the certification effort this year.

Actions
- Tomás to negotiate a framework agreement with Ostra Motion covering pricing, MOQ and a 2027 capacity reservation, by 12 Dec.
- Elena to write the Ostra OM-50 qualification test plan (thermal, vibration, 500h soak), by 5 Dec.
- Aisha to send Kalter the updated 2027 demand forecast, by 31 Oct.
- Oliver to add the dual-sourcing premium as a line in the 2027 budget, by 4 Dec.

Open questions
- Will Ostra's controller need changes on our side beyond the protocol layer, e.g. current limits or encoder input?
- Who pays for Ostra's tooling if we commit to 30%?
