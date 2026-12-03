-- Poop Map v3: a poop can have more than one type (e.g. hard + long).
-- Adds a `poop_types` list and copies over the old single `poop_type`.
-- The old column stays so older app versions keep working.

alter table public.posts
  add column if not exists poop_types text[] not null default '{}'
  check (poop_types <@ array['long', 'short', 'hard', 'solid', 'liquid']::text[]);

update public.posts
set poop_types = array[poop_type]
where poop_type is not null and poop_types = '{}';
