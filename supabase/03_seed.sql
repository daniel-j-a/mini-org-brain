-- Mini Org Brain: seed data for Brightfold Robotics (made up)
-- Brightfold is a ~40-person Bristol hardware scale-up building "Picker One",
-- an autonomous strawberry-picking robot for glasshouses.
--
-- WARNING: this RESETS every table, including ingested meetings. After running it, re-ingest the meeting notes.
--
-- Candidate and PO dates are relative to brain.today() (the demo clock, see 04_freeze_demo_date.sql).
-- Planted problems are marked with  -- PLANTED.

truncate brain.purchase_orders, brain.suppliers, brain.candidate_stage_history, brain.candidates,
         brain.actions, brain.decisions, brain.meetings, brain.people
  restart identity cascade;

-- People (12) -------------------------------------------------------------------
insert into brain.people (full_name, email, role, team, slack_handle, status, left_on) values
  ('Hannah Okafor',    'hannah@brightfold.example',  'CEO',                     'Leadership',  '@hannah',  'active', null),
  ('Marcus Lindqvist', 'marcus@brightfold.example',  'CTO',                     'Engineering', '@marcus',  'active', null),
  ('Priya Raman',      'priya@brightfold.example',   'Head of Operations',      'Operations',  '@priya',   'active', null),
  ('Tomás Reyes',      'tomas@brightfold.example',   'Procurement Manager',     'Operations',  '@tomas',   'left',   date '2026-10-31'), -- PLANTED: has left, still owns things
  ('Elena Petrova',    'elena@brightfold.example',   'Hardware Lead',           'Engineering', '@elena',   'active', null),
  ('Sam Whitfield',    'sam@brightfold.example',     'Firmware Lead',           'Engineering', '@sam',     'active', null),
  ('Aisha Bello',      'aisha@brightfold.example',   'Supply Chain Lead',       'Operations',  '@aisha',   'active', null),
  ('Jonah Clarke',     'jonah@brightfold.example',   'Mechanical Engineer',     'Engineering', '@jonah',   'active', null),
  ('Grace Mwangi',     'grace@brightfold.example',   'Talent Partner',          'People',      '@grace',   'active', null),
  ('Oliver Brandt',    'oliver@brightfold.example',  'Finance Manager',         'Finance',     '@oliver',  'active', null),
  ('Ruth Adeyemi',     'ruth@brightfold.example',    'Product Manager',         'Product',     '@ruth',    'active', null),
  ('Kenji Watanabe',   'kenji@brightfold.example',   'QA & Compliance Lead',    'Engineering', '@kenji',   'active', null);

-- Suppliers (10) ------------------------------------------------------------------
insert into brain.suppliers (name, category, country, owner_id, status, payment_terms, source_url)
select s.name, s.category, s.country, p.id, s.status, s.terms,
       'https://erp.brightfold.example/suppliers/' || s.slug
from (values
  ('Kalter Drives GmbH',         'Motor controllers',        'Germany',     'Aisha Bello',     'active',     'Net 30', 'kalter'),
  ('Ostra Motion',               'Motor controllers',        'Poland',      'Tomás Reyes',     'onboarding', 'Net 45', 'ostra'),   -- PLANTED: owner has left
  ('Voltcell Energy',            'Battery packs',            'UK',          'Priya Raman',     'active',     'Net 30', 'voltcell'),
  ('Shenzhen Brightway PCB',     'PCB fab & assembly',       'China',       'Elena Petrova',   'active',     '50% upfront', 'brightway'),
  ('Alutec Extrusions',          'Aluminium frames',         'UK',          'Jonah Clarke',    'active',     'Net 30', 'alutec'),
  ('Optiview Imaging',           'Stereo cameras',           'Germany',     'Marcus Lindqvist','active',     'Net 30', 'optiview'),
  ('Gripworks Soft Robotics',    'Grippers / end effectors', 'Netherlands', 'Jonah Clarke',    'active',     'Net 30', 'gripworks'),
  ('Northgate Logistics',        'Freight forwarding',       'UK',          'Aisha Bello',     'active',     'Net 14', 'northgate'),
  ('Precision Fasteners Ltd',    'Fasteners',                'UK',          'Jonah Clarke',    'active',     'Net 30', 'precision'),
  ('Certa Compliance Labs',      'CE / EMC testing',         'UK',          'Kenji Watanabe',  'active',     'Net 30', 'certa')
) as s(name, category, country, owner, status, terms, slug)
join brain.people p on p.full_name = s.owner;

-- Purchase orders (20) --------------------------------------------------------------
-- Columns: po_number, supplier, owner (null = none), description, amount, status,
--          raised_on, status_changed_at, expected_delivery
insert into brain.purchase_orders (po_number, supplier_id, owner_id, description, amount, status,
                                   raised_on, status_changed_at, expected_delivery, source_url)
select v.po, s.id, p.id, v.descr, v.amount, v.status, v.raised, v.changed, v.eta,
       'https://erp.brightfold.example/po/' || v.po
from (values
  ('PO-26-0101', 'Kalter Drives GmbH',      'Aisha Bello',     'MC-48 motor controllers, batch 1 (120 units)',   38400.00, 'sent',              brain.today() - 40, brain.today() - 35, brain.today() + 20),
  ('PO-26-0102', 'Voltcell Energy',         'Priya Raman',     '48V battery packs (60 units)',                   27600.00, 'received',          brain.today() - 50, brain.today() - 10, brain.today() - 10),
  ('PO-26-0103', 'Shenzhen Brightway PCB',  'Elena Petrova',   'EVT2 main control board, 50 pcs assembled',      14250.00, 'sent',              brain.today() - 20, brain.today() - 18, brain.today() + 15),
  ('PO-26-0104', 'Alutec Extrusions',       'Jonah Clarke',    'Chassis frame extrusions, EVT2 set',              6820.00, 'approved',          brain.today() - 12, brain.today() - 10, brain.today() + 18),
  ('PO-26-0105', 'Optiview Imaging',        'Marcus Lindqvist','OV-3 stereo cameras, evaluation (10 units)',      9900.00, 'approved',          brain.today() - 9,  brain.today() - 7,  brain.today() + 25),
  ('PO-26-0106', 'Gripworks Soft Robotics', 'Jonah Clarke',    'Gripper v3 tooling',                              4300.00, 'received',          brain.today() - 45, brain.today() - 20, brain.today() - 20),
  ('PO-26-0107', 'Precision Fasteners Ltd', 'Jonah Clarke',    'Fastener kits, EVT1',                             1180.00, 'closed',            brain.today() - 60, brain.today() - 40, brain.today() - 45),
  ('PO-26-0108', 'Ostra Motion',            'Tomás Reyes',     'OM-50 sample motor controllers (20 units)',       7400.00, 'sent',              date '2026-10-14', date '2026-10-16', brain.today() + 10), -- PLANTED: owner left
  ('PO-26-0109', 'Kalter Drives GmbH',      'Tomás Reyes',     '2027 tooling deposit for MC-48 line',            18000.00, 'awaiting_approval', date '2026-10-21', date '2026-10-21', null),               -- PLANTED: owner left + stale
  ('PO-26-0110', 'Certa Compliance Labs',   'Kenji Watanabe',  'EMC pre-compliance test day',                     3450.00, 'awaiting_approval', brain.today() - 31, brain.today() - 31, null),               -- PLANTED: stale
  ('PO-26-0111', 'Northgate Logistics',     null,              'EU inbound freight, November consolidation',      2150.00, 'approved',          brain.today() - 8,  brain.today() - 6,  brain.today() + 5),  -- PLANTED: no owner
  ('PO-26-0112', 'Precision Fasteners Ltd', null,              'M5 stainless fasteners restock',                   640.00, 'draft',             brain.today() - 4,  brain.today() - 4,  null),               -- PLANTED: no owner
  ('PO-26-0113', 'Voltcell Energy',         'Priya Raman',     'BMS firmware rework (engineering services)',      3900.00, 'approved',          brain.today() - 11, brain.today() - 9,  brain.today() + 14),
  ('PO-26-0114', 'Shenzhen Brightway PCB',  'Elena Petrova',   'SMT stencils and test fixtures',                  1320.00, 'sent',              brain.today() - 6,  brain.today() - 5,  brain.today() + 21),
  ('PO-26-0115', 'Alutec Extrusions',       'Jonah Clarke',    'Machined custom brackets',                        2780.00, 'draft',             brain.today() - 3,  brain.today() - 3,  null),
  ('PO-26-0116', 'Optiview Imaging',        'Marcus Lindqvist','Camera calibration targets',                       860.00, 'received',          brain.today() - 25, brain.today() - 12, brain.today() - 12),
  ('PO-26-0117', 'Kalter Drives GmbH',      'Aisha Bello',     'MC-48 motor controllers, batch 2 (Q1 build)',    46100.00, 'draft',             brain.today() - 5,  brain.today() - 5,  null),
  ('PO-26-0118', 'Gripworks Soft Robotics', 'Jonah Clarke',    'Gripper v4 prototypes (8 units)',                 5600.00, 'awaiting_approval', brain.today() - 7,  brain.today() - 7,  null),
  ('PO-26-0119', 'Northgate Logistics',     'Aisha Bello',     'UK domestic freight, Q4',                         1900.00, 'approved',          brain.today() - 13, brain.today() - 11, brain.today() + 3),
  ('PO-26-0120', 'Certa Compliance Labs',   'Kenji Watanabe',  'CE technical file review',                        2250.00, 'draft',             brain.today() - 2,  brain.today() - 2,  null)
) as v(po, supplier, owner, descr, amount, status, raised, changed, eta)
join brain.suppliers s on s.name = v.supplier
left join brain.people p on p.full_name = v.owner;

-- Candidates (15) ---------------------------------------------------------------------
-- Stuck = active stage for more than 14 days. Only the two PLANTED ones exceed it.
insert into brain.candidates (full_name, role, stage, stage_entered_at, hiring_manager_id, source, source_url)
select v.name, v.role, v.stage, brain.today() - v.days_ago, p.id, v.source,
       'https://ats.brightfold.example/candidates/' || lower(replace(v.name, ' ', '-'))
from (values
  ('Leo Hartmann', 'Senior Firmware Engineer',     'onsite',         26, 'Sam Whitfield',    'Referral'),   -- PLANTED: stuck
  ('Ines Duarte',  'Senior Firmware Engineer',     'tech_interview',  5, 'Sam Whitfield',    'LinkedIn'),
  ('Ben Foster',   'Senior Firmware Engineer',     'screen',          3, 'Sam Whitfield',    'Agency'),
  ('Kofi Mensah',  'Senior Firmware Engineer',     'rejected',        9, 'Sam Whitfield',    'LinkedIn'),
  ('Maya Chen',    'Computer Vision Engineer',     'offer',          23, 'Marcus Lindqvist', 'Referral'),   -- PLANTED: stuck
  ('Arjun Nair',   'Computer Vision Engineer',     'onsite',          4, 'Marcus Lindqvist', 'Careers page'),
  ('Clara Weiss',  'Computer Vision Engineer',     'applied',         2, 'Marcus Lindqvist', 'Careers page'),
  ('Sofia Marin',  'Procurement Manager',          'screen',          6, 'Priya Raman',      'Agency'),
  ('Tom Ellery',   'Procurement Manager',          'applied',         1, 'Priya Raman',      'LinkedIn'),
  ('Nadia Haddad', 'Procurement Manager',          'onsite',          8, 'Priya Raman',      'Agency'),
  ('Callum Price', 'Field Robotics Technician',    'hired',          12, 'Priya Raman',      'Careers page'),
  ('Zara Iqbal',   'Field Robotics Technician',    'offer',           3, 'Priya Raman',      'Referral'),
  ('Luis Ortega',  'Field Robotics Technician',    'screen',         10, 'Priya Raman',      'Careers page'),
  ('Freya Nilsson','Mechanical Design Engineer',   'tech_interview',  7, 'Jonah Clarke',     'LinkedIn'),
  ('Ethan Moore',  'Mechanical Design Engineer',   'applied',         4, 'Jonah Clarke',     'Careers page')
) as v(name, role, stage, days_ago, hm, source)
join brain.people p on p.full_name = v.hm;

-- Stage history: earlier stages for the two stuck candidates, then the current stage for everyone.
insert into brain.candidate_stage_history (candidate_id, stage, entered_at, exited_at)
select c.id, h.stage, brain.today() - h.entered_days_ago, brain.today() - h.exited_days_ago
from (values
  ('Leo Hartmann', 'applied',        48, 44),
  ('Leo Hartmann', 'screen',         44, 37),
  ('Leo Hartmann', 'tech_interview', 37, 26),
  ('Maya Chen',    'applied',        45, 41),
  ('Maya Chen',    'screen',         41, 35),
  ('Maya Chen',    'tech_interview', 35, 30),
  ('Maya Chen',    'onsite',         30, 23)
) as h(name, stage, entered_days_ago, exited_days_ago)
join brain.candidates c on c.full_name = h.name;

insert into brain.candidate_stage_history (candidate_id, stage, entered_at)
select id, stage, stage_entered_at from brain.candidates;
