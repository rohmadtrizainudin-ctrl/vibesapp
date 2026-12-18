create or replace function profile_stats(uid uuid) returns json language sql stable set search_path=public as
$$ select json_build_object(
 'followers',(select count(*) from follows where following=uid),
 'following',(select count(*) from follows where follower=uid),
 'likes',(select count(*) from reel_likes l join reels r on r.id=l.reel_id where r.user_id=uid)) $$;
