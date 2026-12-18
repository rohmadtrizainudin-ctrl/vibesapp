-- Jalankan ini HANYA jika database VibesApp lama sudah memakai supabase.sql versi awal.
-- Ambil backup database terlebih dahulu. Script ini menambah kolom/fitur tanpa menghapus data.

alter table public.profiles add column if not exists avatar_url text;

alter table public.messages add column if not exists image_url text;
alter table public.messages alter column body set default '';
alter table public.messages drop constraint if exists messages_body_check;
alter table public.messages add constraint messages_body_or_image_check
  check (char_length(body) <= 2000 and (char_length(body) > 0 or image_url is not null));
alter table public.messages drop constraint if exists messages_check;
alter table public.messages add constraint messages_room_pair_check
  check (room = least(sender::text, receiver::text) || '_' || greatest(sender::text, receiver::text));

create table if not exists public.reel_comments (
  id bigint generated always as identity primary key,
  reel_id bigint not null references public.reels(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists reel_comments_reel_created_idx on public.reel_comments (reel_id, created_at);

alter table public.profiles enable row level security;
alter table public.messages enable row level security;
alter table public.reel_comments enable row level security;

drop policy if exists "ubah profil sendiri" on public.profiles;
create policy "ubah profil sendiri" on public.profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "kirim pesan" on public.messages;
drop policy if exists "kirim pesan sebagai diri sendiri" on public.messages;
create policy "kirim pesan sebagai diri sendiri" on public.messages
  for insert to authenticated with check (
    auth.uid() = sender and auth.uid() <> receiver and
    room = least(sender::text, receiver::text) || '_' || greatest(sender::text, receiver::text)
  );

drop policy if exists "lihat komentar" on public.reel_comments;
create policy "lihat komentar" on public.reel_comments for select to authenticated using (true);
drop policy if exists "buat komentar sendiri" on public.reel_comments;
create policy "buat komentar sendiri" on public.reel_comments for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "hapus komentar sendiri" on public.reel_comments;
create policy "hapus komentar sendiri" on public.reel_comments for delete to authenticated using (auth.uid() = user_id);

grant select, update on public.profiles to authenticated;
grant select, insert on public.messages, public.reel_comments to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('reels', 'reels', true, 52428800, array['video/mp4','video/quicktime','video/webm']),
  ('avatars', 'avatars', true, 5242880, array['image/jpeg','image/png','image/webp']),
  ('chat-images', 'chat-images', true, 10485760, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "unggah file ke folder sendiri vibesapp" on storage.objects;
create policy "unggah file ke folder sendiri vibesapp" on storage.objects
  for insert to authenticated with check (
    bucket_id in ('reels','avatars','chat-images') and
    (storage.foldername(name))[1] = auth.uid()::text
  );
drop policy if exists "hapus file sendiri vibesapp" on storage.objects;
create policy "hapus file sendiri vibesapp" on storage.objects
  for delete to authenticated using (
    bucket_id in ('reels','avatars','chat-images') and
    (storage.foldername(name))[1] = auth.uid()::text
  );
