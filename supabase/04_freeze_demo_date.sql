-- Mini Org Brain: freeze the demo clock
-- Run after 02_functions.sql. On a fresh setup run it BEFORE 03_seed.sql (order 01, 02, 04, 03),
-- so the seed's relative dates are anchored to the frozen date. Every overdue/stuck/stale calculation then behaves as if today
-- is 19 Nov 2026, the date the seed data and meeting notes were designed around.
-- Safe to re-run. Does not change any data.

insert into brain.settings (key, value) values ('as_of_date', '2026-11-19')
on conflict (key) do update set value = excluded.value;

select brain.today() as demo_today;

-- To go back to the real date:
--   delete from brain.settings where key = 'as_of_date';
