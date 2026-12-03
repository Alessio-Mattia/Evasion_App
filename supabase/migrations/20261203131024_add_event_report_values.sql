-- New values for the reports of events (add_event_reports). On their own:
-- a value added to an enum cannot be used in the same transaction.

-- An event (a group shown on the map).
alter type public.report_target add value 'group';

-- An event that puts people in danger.
alter type public.report_reason add value 'dangerous';
