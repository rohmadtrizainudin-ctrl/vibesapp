-- VibesApp 1.2.0: feed foto, stories, bookmark, koleksi, hashtag, jelajah, bio profil.
-- Jalankan SETELAH update_1.1.0.sql dan update_1.1.1.sql. Aman dijalankan satu kali.

-- Bio profil
alter table profiles add column if not exists bio text not null default '' check (char_length(bio) <= 160);
revoke update on profiles from anon, authenticated;
grant update(name, avatar_url, hidden, bio) on profiles to authenticated;

-- Postingan foto
create table posts(
 id bigint generated always as identity primary key,
 user_id uuid not null references profiles on delete cascade,
 caption text not null default '' check (char_length(caption) <= 2200),
 created_at timestamptz not null default now());
create index posts_user_idx on posts(user_id, created_at desc);
create index posts_created_idx on posts(created_at desc);

create table post_media(
 id bigint generated always as identity primary key,
 post_id bigint not null references posts on delete cascade,
 url text not null,
 position int not null default 0);
create index post_media_post_idx on post_media(post_id, position);

create table post_likes(
 post_id bigint references posts on delete cascade,
 user_id uuid references profiles on delete cascade,
 primary key(post_id, user_id));

create table post_comments(
 id bigint generated always as identity primary key,
 post_id bigint not null references posts on delete cascade,
 user_id uuid not null references profiles on delete cascade,
 body text not null check (char_length(body) between 1 and 500),
 created_at timestamptz not null default now());
create index post_comments_post_idx on post_comments(post_id, created_at);

create table post_tags(
 post_id bigint references posts on delete cascade,
 tag text not null,
 primary key(post_id, tag));
create index post_tags_tag_idx on post_tags(tag);

-- Bookmark dan koleksi
create table bookmarks(
 user_id uuid references profiles on delete cascade,
 post_id bigint references posts on delete cascade,
 created_at timestamptz not null default now(),
 primary key(user_id, post_id));

create table collections(
 id bigint generated always as identity primary key,
 user_id uuid not null references profiles on delete cascade,
 name text not null check (char_length(name) between 1 and 60),
 created_at timestamptz not null default now());

create table collection_items(
 collection_id bigint references collections on delete cascade,
 post_id bigint references posts on delete cascade,
 primary key(collection_id, post_id));

-- Stories (aktif 24 jam)
create table stories(
 id bigint generated always as identity primary key,
 user_id uuid not null references profiles on delete cascade,
 image_url text not null,
 created_at timestamptz not null default now());
create index stories_user_idx on stories(user_id, created_at);

create table story_views(
 story_id bigint references stories on delete cascade,
 user_id uuid references profiles on delete cascade,
 primary key(story_id, user_id));

-- RLS
alter table posts enable row level security;
alter table post_media enable row level security;
alter table post_likes enable row level security;
alter table post_comments enable row level security;
alter table post_tags enable row level security;
alter table bookmarks enable row level security;
alter table collections enable row level security;
alter table collection_items enable row level security;
alter table stories enable row level security;
alter table story_views enable row level security;

create policy p_read on posts for select to authenticated using(true);
create policy p_add on posts for insert to authenticated with check(user_id=auth.uid());
create policy p_del on posts for delete to authenticated using(user_id=auth.uid());

create policy pm_read on post_media for select to authenticated using(true);
create policy pm_add on post_media for insert to authenticated
 with check(exists(select 1 from posts where id=post_id and user_id=auth.uid()));

create policy pl_read on post_likes for select to authenticated using(true);
create policy pl_add on post_likes for insert to authenticated with check(user_id=auth.uid());
create policy pl_del on post_likes for delete to authenticated using(user_id=auth.uid());

create policy pc_read on post_comments for select to authenticated using(true);
create policy pc_add on post_comments for insert to authenticated with check(user_id=auth.uid());
create policy pc_del on post_comments for delete to authenticated
 using(user_id=auth.uid() or exists(select 1 from posts where id=post_id and user_id=auth.uid()));

create policy pt_read on post_tags for select to authenticated using(true);

create policy bm_read on bookmarks for select to authenticated using(user_id=auth.uid());
create policy bm_add on bookmarks for insert to authenticated with check(user_id=auth.uid());
create policy bm_del on bookmarks for delete to authenticated using(user_id=auth.uid());

create policy co_read on collections for select to authenticated using(true);
create policy co_add on collections for insert to authenticated with check(user_id=auth.uid());
create policy co_del on collections for delete to authenticated using(user_id=auth.uid());

create policy ci_read on collection_items for select to authenticated using(true);
create policy ci_add on collection_items for insert to authenticated
 with check(exists(select 1 from collections where id=collection_id and user_id=auth.uid()));
create policy ci_del on collection_items for delete to authenticated
 using(exists(select 1 from collections where id=collection_id and user_id=auth.uid()));

create policy st_read on stories for select to authenticated
 using(created_at > now() - interval '24 hours' and (user_id=auth.uid()
  or exists(select 1 from follows where follower=auth.uid() and following=stories.user_id)));
create policy st_add on stories for insert to authenticated with check(user_id=auth.uid());
create policy st_del on stories for delete to authenticated using(user_id=auth.uid());

create policy sv_read on story_views for select to authenticated using(user_id=auth.uid());
create policy sv_add on story_views for insert to authenticated with check(user_id=auth.uid());

grant select, insert, delete on posts, post_likes, post_comments, bookmarks, collections, stories to authenticated;
grant select, insert on post_media, collection_items, story_views to authenticated;
grant delete on collection_items to authenticated;
grant select on post_tags to authenticated;

-- Akun yang diblokir tidak bisa membuat konten baru
do $$ declare t text; begin
 foreach t in array array['posts','post_comments','post_likes','stories','bookmarks','collections'] loop
  execute format('create policy ban_%s on %I as restrictive for insert to authenticated with check(not_banned())',t,t);
 end loop; end $$;

-- Hashtag diambil otomatis dari caption
create or replace function extract_tags() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into post_tags(post_id, tag)
 select distinct new.id, lower(m[1]) from regexp_matches(new.caption, '#([[:alnum:]_]{1,50})', 'g') as m
 on conflict do nothing;
 return new;
end $$;
create trigger posts_tags after insert on posts for each row execute function extract_tags();

-- Feed. mode: following | explore | tag | user | bookmarks | collection | one
create or replace function feed(mode text, q text default '', lim int default 20, off int default 0)
returns json language sql stable set search_path=public as $$
with base as (
 select p.*, row_number() over (order by
   case when mode='explore' then (select count(*) from post_likes l where l.post_id=p.id) else 0 end desc,
   p.created_at desc) as rn
 from posts p join profiles a on a.id=p.user_id
 where not a.banned and case mode
  when 'following' then p.user_id=auth.uid()
    or exists(select 1 from follows f where f.follower=auth.uid() and f.following=p.user_id)
  when 'explore' then not a.hidden
  when 'tag' then exists(select 1 from post_tags t where t.post_id=p.id and t.tag=lower(q))
  when 'user' then p.user_id=q::uuid
  when 'bookmarks' then exists(select 1 from bookmarks b where b.post_id=p.id and b.user_id=auth.uid())
  when 'collection' then exists(select 1 from collection_items c where c.post_id=p.id and c.collection_id=q::bigint)
  when 'one' then p.id=q::bigint
  else false end
 order by rn limit lim offset off)
select coalesce(json_agg(json_build_object(
 'id', b.id, 'user_id', b.user_id, 'caption', b.caption, 'created_at', b.created_at,
 'author', json_build_object('name', a.name, 'avatar_url', a.avatar_url, 'verified', a.verified),
 'media', (select coalesce(json_agg(m.url order by m.position), '[]'::json) from post_media m where m.post_id=b.id),
 'likes', (select count(*) from post_likes l where l.post_id=b.id),
 'comments', (select count(*) from post_comments c where c.post_id=b.id),
 'liked', exists(select 1 from post_likes l where l.post_id=b.id and l.user_id=auth.uid()),
 'saved', exists(select 1 from bookmarks k where k.post_id=b.id and k.user_id=auth.uid())
) order by b.rn), '[]'::json)
from base b join profiles a on a.id=b.user_id $$;

-- Hashtag populer 7 hari terakhir
create or replace function trending_tags() returns json language sql stable set search_path=public as $$
select coalesce(json_agg(json_build_object('tag', x.tag, 'n', x.n) order by x.n desc, x.tag), '[]'::json)
from (select t.tag, count(*) n from post_tags t join posts p on p.id=t.post_id
 where p.created_at > now() - interval '7 days' group by t.tag order by n desc, t.tag limit 15) x $$;

-- Baris stories: diri sendiri dan akun yang diikuti
create or replace function story_rail() returns json language sql stable set search_path=public as $$
select coalesce(json_agg(json_build_object('user_id', u.id, 'name', u.name, 'avatar_url', u.avatar_url,
  'count', u.c, 'seen', u.seen) order by (u.id=auth.uid()) desc, u.seen, u.last desc), '[]'::json)
from (select p.id, p.name, p.avatar_url, count(*) c, max(s.created_at) last,
  bool_and(exists(select 1 from story_views v where v.story_id=s.id and v.user_id=auth.uid())) seen
 from stories s join profiles p on p.id=s.user_id
 where s.created_at > now() - interval '24 hours' and not p.banned
  and (p.id=auth.uid() or exists(select 1 from follows f where f.follower=auth.uid() and f.following=p.id))
 group by p.id, p.name, p.avatar_url) u $$;

-- Statistik profil, kini termasuk jumlah postingan
create or replace function profile_stats(uid uuid) returns json language sql stable set search_path=public as $$
select json_build_object(
 'followers', (select count(*) from follows where following=uid),
 'following', (select count(*) from follows where follower=uid),
 'posts', (select count(*) from posts where user_id=uid),
 'likes', (select count(*) from reel_likes l join reels r on r.id=l.reel_id where r.user_id=uid)
  + (select count(*) from post_likes l join posts p on p.id=l.post_id where p.user_id=uid)) $$;

-- Storage untuk foto postingan dan stories
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('posts', 'posts', true, 10485760, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy "baca foto posts vibesapp" on storage.objects
 for select to authenticated using (bucket_id = 'posts');
create policy "unggah foto posts sendiri vibesapp" on storage.objects
 for insert to authenticated with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "hapus foto posts sendiri vibesapp" on storage.objects
 for delete to authenticated using (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
