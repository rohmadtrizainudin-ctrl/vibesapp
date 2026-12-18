alter table profiles add column if not exists verified boolean not null default false,
 add column if not exists banned boolean not null default false,
 add column if not exists is_admin boolean not null default false,
 add column if not exists hidden boolean not null default false;
revoke update on profiles from anon, authenticated;
grant update(name, avatar_url, hidden) on profiles to authenticated;

create table if not exists follows(
 follower uuid references profiles on delete cascade,
 following uuid references profiles on delete cascade,
 primary key(follower, following), check(follower<>following));
alter table follows enable row level security;
create policy f_read on follows for select to authenticated using(true);
create policy f_add on follows for insert to authenticated with check(follower=auth.uid());
create policy f_del on follows for delete to authenticated using(follower=auth.uid());
grant select, insert, delete on follows to authenticated;

create or replace function not_banned() returns boolean language sql stable security definer set search_path=public as
$$ select not coalesce((select banned from profiles where id=auth.uid()),false) $$;
do $$ declare t text; begin
 foreach t in array array['messages','reels','reel_comments','reel_likes','follows'] loop
  execute format('create policy ban_%s on %I as restrictive for insert to authenticated with check(not_banned())',t,t);
 end loop; end $$;

create or replace function friends() returns setof profiles language sql stable set search_path=public as
$$ select p.* from profiles p where not p.banned
 and exists(select 1 from follows where follower=auth.uid() and following=p.id)
 and exists(select 1 from follows where following=auth.uid() and follower=p.id) order by name $$;
create or replace function requests() returns setof profiles language sql stable set search_path=public as
$$ select p.* from profiles p where not p.banned
 and exists(select 1 from messages where sender=p.id and receiver=auth.uid())
 and p.id not in (select id from friends()) $$;
create or replace function people(q text) returns setof profiles language sql stable set search_path=public as
$$ select p.* from profiles p where p.id<>auth.uid() and not p.banned and case when q<>'' then p.name ilike '%'||q||'%'
 else not p.hidden and not exists(select 1 from follows where follower=auth.uid() and following=p.id)
  and (exists(select 1 from follows where follower=p.id and following=auth.uid())
   or exists(select 1 from follows a join follows b on b.follower=a.following where a.follower=auth.uid() and b.following=p.id))
 end order by name limit 30 $$;
create or replace function admin_set(target uuid, is_banned boolean, is_verified boolean) returns void
language plpgsql security definer set search_path=public as $$ begin
 if not exists(select 1 from profiles where id=auth.uid() and is_admin and not banned) then raise exception 'Bukan admin'; end if;
 update profiles set banned=is_banned, verified=is_verified where id=target and not is_admin;
end $$;
