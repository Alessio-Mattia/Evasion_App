-- A private group of friends (create_private_groups). On its own: a value
-- added to an enum cannot be used in the same transaction.
alter type public.group_kind add value 'private';
