-- VibesApp: jalankan sekali di Supabase > SQL Editor pada proyek baru.
-- Gunakan anon/publishable key di aplikasi, jangan pernah gunakan service_role.

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  avatar_url text
);

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, name)
  values (new.id, coalesce(nullif(new.raw_user_meta_data->>'name', ''), 'Pengguna'));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create table public.messages (
  id bigint generated always as identity primary key,
  room text not null,
  sender uuid not null references public.profiles(id) on delete cascade,
  receiver uuid not null references public.profiles(id) on delete cascade,
  body text not null default '',
  image_url text,
  created_at timestamptz not null default now(),
  check (char_length(body) <= 2000),
  check (char_length(body) > 0 or image_url is not null),
  check (room = least(sender::text, receiver::text) || '_' || greatest(sender::text, receiver::text)),
  check (sender <> receiver)
);
create index messages_room_created_idx on public.messages (room, created_at);

create table public.reels (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  video_url text not null,
  caption text not null default '',
  created_at timestamptz not null default now()
);

create table public.reel_likes (
  reel_id bigint not null references public.reels(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (reel_id, user_id)
);

create table public.reel_comments (
  id bigint generated always as identity primary key,
  reel_id bigint not null references public.reels(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index reel_comments_reel_created_idx on public.reel_comments (reel_id, created_at);

alter table public.profiles enable row level security;
alter table public.messages enable row level security;
alter table public.reels enable row level security;
alter table public.reel_likes enable row level security;
alter table public.reel_comments enable row level security;

create policy "profil dapat dilihat pengguna login" on public.profiles
  for select to authenticated using (true);
create policy "ubah profil sendiri" on public.profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

create policy "baca pesan yang melibatkan diri" on public.messages
  for select to authenticated using (auth.uid() in (sender, receiver));
create policy "kirim pesan sebagai diri sendiri" on public.messages
  for insert to authenticated with check (
    auth.uid() = sender and auth.uid() <> receiver and
    room = least(sender::text, receiver::text) || '_' || greatest(sender::text, receiver::text)
  );

create policy "lihat reels" on public.reels for select to authenticated using (true);
create policy "unggah reels sendiri" on public.reels for insert to authenticated with check (auth.uid() = user_id);

create policy "lihat like" on public.reel_likes for select to authenticated using (true);
create policy "beri like sendiri" on public.reel_likes for insert to authenticated with check (auth.uid() = user_id);
create policy "batal like sendiri" on public.reel_likes for delete to authenticated using (auth.uid() = user_id);

create policy "lihat komentar" on public.reel_comments for select to authenticated using (true);
create policy "buat komentar sendiri" on public.reel_comments for insert to authenticated with check (auth.uid() = user_id);
create policy "hapus komentar sendiri" on public.reel_comments for delete to authenticated using (auth.uid() = user_id);

grant select, update on public.profiles to authenticated;
grant select, insert on public.messages, public.reels, public.reel_comments to authenticated;
grant select, insert, delete on public.reel_likes to authenticated;

alter publication supabase_realtime add table public.messages;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('reels', 'reels', true, 52428800, array['video/mp4','video/quicktime','video/webm']),
  ('avatars', 'avatars', true, 5242880, array['image/jpeg','image/png','image/webp']),
  ('chat-images', 'chat-images', true, 10485760, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy "baca file publik vibesapp" on storage.objects
  for select to authenticated using (bucket_id in ('reels','avatars','chat-images'));
create policy "unggah file ke folder sendiri vibesapp" on storage.objects
  for insert to authenticated with check (
    bucket_id in ('reels','avatars','chat-images') and
    (storage.foldername(name))[1] = auth.uid()::text
  );
create policy "hapus file sendiri vibesapp" on storage.objects
  for delete to authenticated using (
    bucket_id in ('reels','avatars','chat-images') and
    (storage.foldername(name))[1] = auth.uid()::text
  );
