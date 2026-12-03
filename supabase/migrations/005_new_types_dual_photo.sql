-- Poop Map v5: new poop types and BeReal-style dual photos.
--
-- Types are now: long, short, pebbles, solid, soft, mushy (shown as "Wet/Mushy"), liquid.
-- "hard" is gone; existing "hard" poops become "pebbles".

-- Swap the type checks for the new list. Done in one migration so there's no moment
-- where bad values could sneak in.
alter table public.posts drop constraint if exists posts_poop_types_check;
alter table public.posts drop constraint if exists posts_poop_type_check;

update public.posts
set poop_types = array_replace(poop_types, 'hard', 'pebbles')
where 'hard' = any(poop_types);

update public.posts
set poop_type = 'pebbles'
where poop_type = 'hard';

alter table public.posts
  add constraint posts_poop_types_check
  check (poop_types <@ array['long', 'short', 'pebbles', 'solid', 'soft', 'mushy', 'liquid']::text[]);

alter table public.posts
  add constraint posts_poop_type_check
  check (poop_type in ('long', 'short', 'pebbles', 'solid', 'soft', 'mushy', 'liquid'));

-- The selfie half of a dual photo (front camera). `image_path` stays the back-camera shot.
alter table public.posts
  add column if not exists front_image_path text;
