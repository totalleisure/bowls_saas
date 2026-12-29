-- Approved competition groups and Diary improvements; excludes Results and accounts.

-- Source: 20261226002529_configurable_competition_groups.sql
-- Additive group stages. Existing knockout RPCs and booked fixtures are retained.
alter table public.club_competitions drop constraint club_competitions_structure_check;
alter table public.club_competitions add constraint club_competitions_structure_check check(structure in ('knockout','groups_knockout'));
alter table public.competition_entries add column group_number integer check(group_number>0);
alter table public.competition_rounds add column stage text not null default 'knockout' check(stage in ('group','knockout'));
alter table public.competition_draw_matches
 add column group_number integer check(group_number>0),
 add column ends_a integer check(ends_a>=0), add column ends_b integer check(ends_b>=0),
 add column side_a_group integer, add column side_b_group integer,
 add column side_a_position integer, add column side_b_position integer,
 add column scheduling_label text, add column planned_date date;

create table public.competition_group_qualifiers (
 competition_id uuid not null references public.club_competitions(id),
 group_number integer not null check(group_number>0),
 position integer not null check(position>0),
 entry_id uuid not null,
 reason text not null default '', actor_user_id uuid not null references auth.users(id),
 confirmed_at timestamptz not null default now(),
 primary key(competition_id,group_number,position), unique(competition_id,entry_id),
 foreign key(entry_id,competition_id) references public.competition_entries(id,competition_id)
);
create table public.competition_group_events (
 id uuid primary key default gen_random_uuid(),
 competition_id uuid not null references public.club_competitions(id),
 actor_user_id uuid not null references auth.users(id),
 action text not null, detail jsonb not null, recorded_at timestamptz not null default now()
);
alter table public.competition_group_qualifiers enable row level security;
alter table public.competition_group_events enable row level security;
create policy group_qualifiers_read on public.competition_group_qualifiers for select to authenticated using(competition_private.can_read(competition_id));
create policy group_events_read on public.competition_group_events for select to authenticated using(exists(select 1 from public.club_competitions c where c.id=competition_id and competition_private.can_manage(c.club_id)));
revoke all on public.competition_group_qualifiers,public.competition_group_events from public,anon,authenticated;
grant select on public.competition_group_qualifiers,public.competition_group_events to authenticated;

create function competition_private.check_group_settings() returns trigger language plpgsql security definer set search_path='' as $$
declare g int; n int; k int;
begin
 if coalesce(new.settings->>'structure','knockout') not in ('knockout','groups_knockout') then raise exception 'Invalid competition structure'; end if;
 new.structure:=coalesce(new.settings->>'structure','knockout');
 if tg_op='UPDATE' and exists(select 1 from public.competition_rounds where competition_id=new.id)
 and (new.structure is distinct from old.structure or (new.settings->'group_count',new.settings->'group_size',new.settings->'qualifiers_per_group') is distinct from (old.settings->'group_count',old.settings->'group_size',old.settings->'qualifiers_per_group')) then
 raise exception 'Discard the unused draft programme before changing group settings'; end if;
 if new.structure='groups_knockout' then
  g:=(new.settings->>'group_count')::int; n:=(new.settings->>'group_size')::int; k:=(new.settings->>'qualifiers_per_group')::int;
  if g is null or n is null or k is null or g not between 1 and 8 or n not between 2 and 12 or k not between 1 and n then raise exception 'Use 1–8 groups, 2–12 entries per group, and 1 to group size qualifiers'; end if;
 end if;
 return new;
end $$;
create trigger validate_group_settings before insert or update on public.club_competitions for each row execute function competition_private.check_group_settings();

create function public.build_competition_group_programme(p_competition_id uuid,p_entry_order uuid[]) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; g int; n int; k int; q int; cap int:=1; windows int; circle int[]; rotated int[];
 gi int; w int; j int; a int; b int; matchno int; rid uuid; mid uuid; rn int:=0; sz int; seeds int[]:=array[1]; nextseeds int[]; x int;
 previous uuid[]; current_ids uuid[]; sa uuid; sb uuid; ag int; bg int; ap int; bp int; ai uuid; bi uuid; byematch boolean;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501'; end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or exists(select 1 from public.competition_rounds where competition_id=c.id) then raise exception 'Select an unused group-stage draft'; end if;
 g:=(c.settings->>'group_count')::int;n:=(c.settings->>'group_size')::int;k:=(c.settings->>'qualifiers_per_group')::int;q:=g*k;
 if cardinality(p_entry_order) is distinct from g*n or (select count(*) from public.competition_entries where competition_id=c.id)<>g*n
 or (select count(distinct e) from unnest(p_entry_order) e)<>g*n
 or exists(select 1 from unnest(p_entry_order) e where not exists(select 1 from public.competition_entries where id=e and competition_id=c.id)) then raise exception 'Allocate every entry once; fill all configured groups'; end if;
 set constraints public.competition_entry_order_unique deferred;
 for j in 1..g*n loop update public.competition_entries set entry_order=j,group_number=(j-1)/n+1 where id=p_entry_order[j]; end loop;
 windows:=case when n%2=0 then n-1 else n end;
 for w in 1..windows loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage) values(c.id,rn,'Group match window '||w,'group') returning id into rid;
  matchno:=0;
  for gi in 1..g loop
   select array_agg(i order by i) into circle from generate_series(1,n+n%2) i;
   if w>1 then for x in 2..w loop circle:=array[circle[1],circle[cardinality(circle)]]||circle[2:cardinality(circle)-1]; end loop; end if;
   for j in 1..cardinality(circle)/2 loop
    a:=circle[j];b:=circle[cardinality(circle)-j+1];
    if a<=n and b<=n then
     matchno:=matchno+1;
     insert into public.competition_draw_matches(competition_id,round_id,match_number,group_number,side_a_kind,side_b_kind,side_a_entry_id,side_b_entry_id,challenger_entry_id)
     values(c.id,rid,matchno,gi,'entry','entry',p_entry_order[(gi-1)*n+a],p_entry_order[(gi-1)*n+b],p_entry_order[(gi-1)*n+a]);
    end if;
   end loop;
  end loop;
 end loop;
 if q=1 then return; end if;
 while cap<q loop cap:=cap*2;nextseeds:='{}';foreach x in array seeds loop nextseeds:=nextseeds||array[x,cap+1-x];end loop;seeds:=nextseeds;end loop;
 sz:=cap;
 while sz>=2 loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage) values(c.id,rn,case sz when 2 then 'Final' when 4 then 'Semi-final' when 8 then 'Quarter-final' else 'Last '||sz end,'knockout') returning id into rid;
  current_ids:='{}';
  for j in 1..sz/2 loop
   ag:=null;bg:=null;ap:=null;bp:=null;sa:=null;sb:=null;byematch:=false;
   if sz=cap then
    a:=seeds[2*j-1];b:=seeds[2*j];
    if a<=q then ag:=(a-1)%g+1;ap:=(a-1)/g+1;end if;
    if b<=q then bg:=(b-1)%g+1;bp:=(b-1)/g+1;end if;
    byematch:=a>q or b>q;
   else sa:=previous[2*j-1];sb:=previous[2*j];end if;
   insert into public.competition_draw_matches(competition_id,round_id,match_number,side_a_kind,side_b_kind,side_a_source_id,side_b_source_id,side_a_group,side_b_group,side_a_position,side_b_position,status,scheduling_label)
   values(c.id,rid,j,case when sa is not null then 'winner' when ag is null then 'bye' else 'entry' end,case when sb is not null then 'winner' when bg is null then 'bye' else 'entry' end,sa,sb,ag,bg,ap,bp,case when byematch then 'bye' else 'to_be_arranged' end,case when sz=2 then coalesce(nullif(c.settings->>'final_label',''),'Finals Weekend — to be confirmed') else 'Date to be confirmed' end) returning id into mid;
   current_ids:=array_append(current_ids,mid);
  end loop;
  previous:=current_ids;sz:=sz/2;
 end loop;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'programme_created',jsonb_build_object('groups',g,'group_size',n,'qualifiers',k,'order',p_entry_order));
end $$;

create function public.competition_group_standings(p_competition_id uuid) returns table(entry_id uuid,group_number int,played bigint,shots_for bigint,shots_against bigint,ends_won bigint,"position" bigint) language sql stable security definer set search_path='' as $$
 with totals as (
 select e.id,e.group_number,count(m.id) filter(where m.status='completed') played,
 coalesce(sum(case when m.side_a_entry_id=e.id then m.score_a else m.score_b end) filter(where m.status='completed'),0)::bigint sf,
 coalesce(sum(case when m.side_a_entry_id=e.id then m.score_b else m.score_a end) filter(where m.status='completed'),0)::bigint sa,
 coalesce(sum(case when m.side_a_entry_id=e.id then m.ends_a else m.ends_b end) filter(where m.status='completed'),0)::bigint ew
 from public.competition_entries e left join public.competition_draw_matches m on m.competition_id=e.competition_id and m.group_number=e.group_number and e.id in(m.side_a_entry_id,m.side_b_entry_id)
 where e.competition_id=p_competition_id and e.group_number is not null and competition_private.can_read(p_competition_id) group by e.id,e.group_number)
 select id,group_number,played,sf,sa,ew,row_number() over(partition by group_number order by sf desc,ew desc,id) from totals;
$$;

create function public.confirm_competition_group_qualifiers(p_competition_id uuid,p_group int,p_entries uuid[],p_reason text default '') returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; k int; i int; recommended uuid[]; complete boolean;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 k:=(c.settings->>'qualifiers_per_group')::int;
 if c.structure<>'groups_knockout' or p_group is null or p_group not between 1 and (c.settings->>'group_count')::int or cardinality(p_entries) is distinct from k or (select count(distinct e) from unnest(p_entries)e)<>k or exists(select 1 from unnest(p_entries)e where not exists(select 1 from public.competition_entries where id=e and competition_id=c.id and group_number=p_group)) then raise exception 'Choose distinct entries from this group for every qualifier slot';end if;
 if exists(select 1 from public.competition_draw_matches where competition_id=c.id and group_number is null and (fixture_id is not null or status in ('result_pending','completed'))) then raise exception 'A knockout match has been booked or played; use an explicit amendment before changing qualifiers';end if;
 select not exists(select 1 from public.competition_draw_matches where competition_id=c.id and group_number=p_group and status<>'completed') into complete;
 select array_agg(entry_id order by position) into recommended from public.competition_group_standings(c.id) where group_number=p_group and position<=k;
 if (not complete or p_entries is distinct from recommended) and length(btrim(coalesce(p_reason,'')))<5 then raise exception 'Give a reason for early or non-recommended qualification';end if;
 delete from public.competition_group_qualifiers where competition_id=c.id and group_number=p_group;
 for i in 1..k loop
  insert into public.competition_group_qualifiers(competition_id,group_number,position,entry_id,reason,actor_user_id) values(c.id,p_group,i,p_entries[i],btrim(p_reason),auth.uid());
 end loop;
 update public.competition_draw_matches m set side_a_entry_id=q.entry_id,challenger_entry_id=q.entry_id from public.competition_group_qualifiers q where m.competition_id=c.id and m.side_a_group=q.group_number and m.side_a_position=q.position and q.competition_id=c.id;
 update public.competition_draw_matches m set side_b_entry_id=q.entry_id from public.competition_group_qualifiers q where m.competition_id=c.id and m.side_b_group=q.group_number and m.side_b_position=q.position and q.competition_id=c.id;
 update public.competition_draw_matches set winner_entry_id=coalesce(side_a_entry_id,side_b_entry_id) where competition_id=c.id and status='bye';
 update public.competition_draw_matches m set side_a_entry_id=s.winner_entry_id from public.competition_draw_matches s where m.competition_id=c.id and m.side_a_source_id=s.id and s.status='bye';
 update public.competition_draw_matches m set side_b_entry_id=s.winner_entry_id from public.competition_draw_matches s where m.competition_id=c.id and m.side_b_source_id=s.id and s.status='bye';
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'qualifiers_confirmed',jsonb_build_object('group',p_group,'entries',p_entries,'reason',p_reason,'recommended',recommended));
end $$;

create function public.record_competition_group_result(p_match_id uuid,p_score_a int,p_score_b int,p_ends_a int,p_ends_b int,p_confirm boolean default false) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; m public.competition_draw_matches; admin boolean;
begin
 select c0.* into c from public.club_competitions c0 join public.competition_draw_matches m0 on m0.competition_id=c0.id where m0.id=p_match_id for update of c0;
 select * into m from public.competition_draw_matches where id=p_match_id for update;
 admin:=coalesce(competition_private.can_manage(c.club_id),false);
 if auth.uid() is null or m.id is null or (not admin and not exists(select 1 from public.competition_entry_members em join public.club_memberships cm on cm.member_profile_id=em.member_profile_id join public.member_profiles mp on mp.id=em.member_profile_id where em.competition_id=c.id and em.entry_id in(m.side_a_entry_id,m.side_b_entry_id) and cm.club_id=c.club_id and cm.is_active and cm.role::text<>'guest' and mp.user_id=auth.uid())) then raise exception 'Only a drawn player or Club Admin may submit a result' using errcode='42501';end if;
 if p_confirm and not admin then raise exception 'Only a Club Admin may confirm results' using errcode='42501';end if;
 if m.group_number is null or c.status<>'published' or m.status in ('bye','completed') or m.side_a_entry_id is null or m.side_b_entry_id is null or p_score_a is null or p_score_b is null or p_ends_a is null or p_ends_b is null or least(p_score_a,p_score_b,p_ends_a,p_ends_b)<0 or p_ends_a+p_ends_b>coalesce((c.settings->>'ends')::int,18) then raise exception 'Enter shots and ends won for a published group match';end if;
 if p_confirm and (m.status<>'result_pending' or (m.score_a,m.score_b,m.ends_a,m.ends_b) is distinct from (p_score_a,p_score_b,p_ends_a,p_ends_b)) then raise exception 'Review the latest submitted result first';end if;
 if not p_confirm and m.status='result_pending' then raise exception 'This result is awaiting confirmation';end if;
 update public.competition_draw_matches set score_a=p_score_a,score_b=p_score_b,ends_a=p_ends_a,ends_b=p_ends_b,status=case when p_confirm then 'completed' else 'result_pending' end,proposed_winner_entry_id=case when p_score_a>p_score_b then m.side_a_entry_id when p_score_b>p_score_a then m.side_b_entry_id end,winner_entry_id=case when not p_confirm then null when p_score_a>p_score_b then m.side_a_entry_id when p_score_b>p_score_a then m.side_b_entry_id end where id=m.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),case when p_confirm then 'group_result_confirmed' else 'group_result_submitted' end,jsonb_build_object('match',m.id,'shots',array[p_score_a,p_score_b],'ends',array[p_ends_a,p_ends_b]));
end $$;

create function public.update_competition_match_schedule(p_match_id uuid,p_label text,p_planned_date date default null) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; m public.competition_draw_matches;
begin
 select c0.* into c from public.club_competitions c0 join public.competition_draw_matches m0 on m0.competition_id=c0.id where m0.id=p_match_id for update of c0;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 select * into m from public.competition_draw_matches where id=p_match_id for update;
 if c.structure<>'groups_knockout' or m.group_number is not null or m.status<>'to_be_arranged' or m.fixture_id is not null or length(btrim(coalesce(p_label,''))) not between 1 and 200 then raise exception 'Select an unbooked later match and a provisional description';end if;
 update public.competition_draw_matches set scheduling_label=btrim(p_label),planned_date=p_planned_date where id=m.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'schedule_description',jsonb_build_object('match',m.id,'label',p_label,'planned_date',p_planned_date));
end $$;

-- Explicit staging review publication. No outbox, emails or calendar bookings.
create function public.publish_competition_group_review(p_competition_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or not exists(select 1 from public.competition_rounds where competition_id=c.id and stage='group') or exists(select 1 from public.competition_rounds where competition_id=c.id and stage='group' and play_by is null) then raise exception 'Review the group programme and set every group deadline first';end if;
 update public.club_competitions set status='published' where id=c.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'published_without_emails','{}');
end $$;

revoke all on function competition_private.check_group_settings() from public,anon,authenticated;
revoke all on function public.build_competition_group_programme(uuid,uuid[]),public.competition_group_standings(uuid),public.confirm_competition_group_qualifiers(uuid,int,uuid[],text),public.record_competition_group_result(uuid,int,int,int,int,boolean),public.update_competition_match_schedule(uuid,text,date),public.publish_competition_group_review(uuid) from public,anon,authenticated;
grant execute on function public.build_competition_group_programme(uuid,uuid[]),public.competition_group_standings(uuid),public.confirm_competition_group_qualifiers(uuid,int,uuid[],text),public.record_competition_group_result(uuid,int,int,int,int,boolean),public.update_competition_match_schedule(uuid,text,date),public.publish_competition_group_review(uuid) to authenticated;


-- Source: 20261226003809_competition_group_review_guards.sql
-- Keep group review changes auditable and outside the existing email outbox.
create function public.update_competition_group_deadline(p_round_id uuid,p_play_by date) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; r public.competition_rounds;
begin
 select c0.* into c from public.club_competitions c0 join public.competition_rounds r0 on r0.competition_id=c0.id where r0.id=p_round_id for update of c0;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 select * into r from public.competition_rounds where id=p_round_id;
 if c.structure<>'groups_knockout' or r.stage<>'group' then raise exception 'Select a group match deadline';end if;
 if c.status='published' and p_play_by is null then raise exception 'Published group deadlines cannot be cleared';end if;
 update public.competition_rounds set play_by=p_play_by where id=r.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'group_deadline',jsonb_build_object('round',r.id,'before',r.play_by,'after',p_play_by));
end $$;

create function public.discard_competition_group_programme(p_competition_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or exists(select 1 from public.competition_draw_matches where competition_id=c.id and (fixture_id is not null or status in ('completed','result_pending'))) then raise exception 'Only an unused draft programme can be discarded';end if;
 delete from public.competition_group_qualifiers where competition_id=c.id;
 update public.competition_draw_matches set side_a_source_id=null,side_b_source_id=null where competition_id=c.id;
 delete from public.competition_draw_matches where competition_id=c.id;
 delete from public.competition_rounds where competition_id=c.id;
 update public.competition_entries set group_number=null where competition_id=c.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'draft_programme_discarded','{}');
end $$;

-- A legacy knockout result endpoint must not confirm an incomplete group result.
create function competition_private.guard_group_result() returns trigger language plpgsql set search_path='' as $$
begin
 if new.group_number is not null and new.status in ('result_pending','completed') and (new.ends_a is null or new.ends_b is null or new.result_kind='walkover') then raise exception 'Use the group result screen and record shots and ends won for both sides';end if;
 return new;
end $$;
create trigger group_result_statistics before insert or update on public.competition_draw_matches for each row execute function competition_private.guard_group_result();

revoke all on function public.update_competition_group_deadline(uuid,date),public.discard_competition_group_programme(uuid),competition_private.guard_group_result() from public,anon,authenticated;
grant execute on function public.update_competition_group_deadline(uuid,date),public.discard_competition_group_programme(uuid) to authenticated;
-- Until group publication messaging is reviewed, group qualification never sends
-- knockout-template automatic messages. Existing knockout behaviour is retained.
CREATE OR REPLACE FUNCTION competition_private.queue_round_ready()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.club_competitions; e uuid; s jsonb; total int; missing int; eligible int;
begin
 if exists(select 1 from public.club_competitions where id=new.competition_id and structure='groups_knockout') then return new; end if;
 if not competition_private.publication_enabled() then return new;end if;
 if new.side_a_entry_id is null or new.side_b_entry_id is null
 or (old.side_a_entry_id is not null and old.side_b_entry_id is not null)
 or new.status<>'to_be_arranged' or new.fixture_id is not null
 or (new.side_a_source_id is null and new.side_b_source_id is null) then return new; end if;
 select * into strict c from public.club_competitions where id=new.competition_id;
 if c.status<>'published' or auth.uid() is null or not competition_private.can_manage(c.club_id) then return new; end if;
 if exists(select 1 from public.competition_draw_matches src
 where src.id in(new.side_a_source_id,new.side_b_source_id) and
 (src.status not in ('completed','bye') or src.winner_entry_id is distinct from
 case when src.id=new.side_a_source_id then new.side_a_entry_id else new.side_b_entry_id end)) then return new; end if;
 select count(*),count(*) filter(where nullif(btrim(mp.email_address),'') is null),
 count(distinct lower(btrim(mp.email_address))) filter(where competition_private.email_recipient_allowed(mp.email_address)
 and exists(select 1 from public.club_memberships cm where cm.club_id=c.club_id and cm.member_profile_id=mp.id and cm.is_active and cm.role::text<>'guest'))
 into total,missing,eligible from public.competition_entry_members em join public.member_profiles mp on mp.id=em.member_profile_id
 where em.competition_id=c.id and em.entry_id in(new.side_a_entry_id,new.side_b_entry_id);
 select jsonb_build_object('matchId',new.id,'clubName',(select name from public.clubs where id=c.club_id),
 'competitions',jsonb_build_array(to_jsonb(c)),
 'entries',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from public.competition_entries x where x.id in(new.side_a_entry_id,new.side_b_entry_id)),
 'entryMembers',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from public.competition_entry_members x where x.competition_id=c.id and x.entry_id in(new.side_a_entry_id,new.side_b_entry_id)),
 'rounds',jsonb_build_array((select to_jsonb(x) from public.competition_rounds x where x.id=new.round_id)),
 'matches',jsonb_build_array(to_jsonb(new)),
 'profiles',(select coalesce(jsonb_agg(jsonb_build_object('id',mp.id,'first_name',mp.first_name,'last_name',mp.last_name,'email_address',mp.email_address,'phone',mp.phone)),'[]')
 from public.member_profiles mp where exists(select 1 from public.competition_entry_members x where x.competition_id=c.id and x.entry_id in(new.side_a_entry_id,new.side_b_entry_id) and x.member_profile_id=mp.id))) into s;
 insert into public.competition_round_ready_events(match_id,competition_id,club_id,actor_user_id,snapshot,total_players,eligible_count,missing_email_count,restricted_count)
 values(new.id,c.id,c.club_id,auth.uid(),s,total,eligible,missing,total-missing-eligible)
 on conflict(match_id) do nothing returning id into e;
 if e is null then return new; end if;
 insert into public.competition_round_ready_deliveries(event_id,member_profile_id,recipient)
 select distinct on(lower(btrim(mp.email_address))) e,mp.id,lower(btrim(mp.email_address))
 from public.competition_entry_members em join public.member_profiles mp on mp.id=em.member_profile_id
 where em.competition_id=c.id and em.entry_id in(new.side_a_entry_id,new.side_b_entry_id)
 and competition_private.email_recipient_allowed(mp.email_address)
 and exists(select 1 from public.club_memberships cm where cm.club_id=c.club_id and cm.member_profile_id=mp.id and cm.is_active and cm.role::text<>'guest')
 order by lower(btrim(mp.email_address)),mp.id;
 return new;
end $function$;



-- Source: 20261226005150_competition_group_result_corrections.sql
create function public.correct_competition_group_result(p_match_id uuid,p_expected jsonb,p_scores int[],p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; m public.competition_draw_matches; before_result jsonb;
begin
 select c0.* into c from public.club_competitions c0 join public.competition_draw_matches m0 on m0.competition_id=c0.id where m0.id=p_match_id for update of c0;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 select * into m from public.competition_draw_matches where id=p_match_id for update;
 before_result:=jsonb_build_object('score_a',m.score_a,'score_b',m.score_b,'ends_a',m.ends_a,'ends_b',m.ends_b,'status',m.status);
 if m.group_number is null or m.status not in ('result_pending','completed') or p_expected is distinct from before_result then raise exception 'Reload and review the latest group result before correcting it';end if;
 if length(btrim(coalesce(p_reason,'')))<5 or cardinality(p_scores) is distinct from 4 or array_position(p_scores,null) is not null or exists(select 1 from unnest(p_scores)s where s<0) or p_scores[3]+p_scores[4]>coalesce((c.settings->>'ends')::int,18) then raise exception 'Enter valid shots, ends won and a correction reason';end if;
 if exists(select 1 from public.competition_draw_matches where competition_id=c.id and group_number is null and (fixture_id is not null or status in ('result_pending','completed'))) then raise exception 'A knockout match is booked or played; an explicit competition amendment is required before changing the group result';end if;
 -- Existing shared-scorecard agreement guard still verifies the corrected scores.
 update public.competition_draw_matches set score_a=p_scores[1],score_b=p_scores[2],ends_a=p_scores[3],ends_b=p_scores[4],status='result_pending',winner_entry_id=null,proposed_winner_entry_id=case when p_scores[1]>p_scores[2] then m.side_a_entry_id when p_scores[2]>p_scores[1] then m.side_b_entry_id end where id=m.id;
 delete from public.competition_group_qualifiers where competition_id=c.id and group_number=m.group_number;
 update public.competition_draw_matches set side_a_entry_id=null,challenger_entry_id=null where competition_id=c.id and side_a_group=m.group_number;
 update public.competition_draw_matches set side_b_entry_id=null where competition_id=c.id and side_b_group=m.group_number;
 update public.competition_draw_matches set winner_entry_id=coalesce(side_a_entry_id,side_b_entry_id) where competition_id=c.id and status='bye';
 update public.competition_draw_matches d set side_a_entry_id=s.winner_entry_id from public.competition_draw_matches s where d.competition_id=c.id and d.side_a_source_id=s.id and s.status='bye';
 update public.competition_draw_matches d set side_b_entry_id=s.winner_entry_id from public.competition_draw_matches s where d.competition_id=c.id and d.side_b_source_id=s.id and s.status='bye';
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'group_result_correction',jsonb_build_object('match',m.id,'before',before_result,'after',p_scores,'reason',btrim(p_reason),'qualifiers_require_reconfirmation',m.group_number));
end $$;
revoke all on function public.correct_competition_group_result(uuid,jsonb,int[],text) from public,anon,authenticated;
grant execute on function public.correct_competition_group_result(uuid,jsonb,int[],text) to authenticated;


-- Source: 20261226005403_competition_group_cross_seeding.sql
-- Retain seeded bye recipients and match the remaining opponents across groups.
create function competition_private.cross_group_seeds(p_seeds int[],p_groups int,p_qualifiers int) returns int[] language plpgsql immutable set search_path='' as $$
declare result int[]:=p_seeds; slots int[]:='{}'; opponents int[]:='{}'; i int; j int; n int; target int; l int; r int; prior int; free_r int;
 owners int[]; choices int[]; via int[]; queue int[]; visited int[]; head int;
begin
 for i in 1..cardinality(p_seeds)/2 loop
  if p_seeds[2*i-1]<=p_qualifiers and p_seeds[2*i]<=p_qualifiers then slots:=array_append(slots,2*i);opponents:=array_append(opponents,p_seeds[2*i]);end if;
 end loop;
 n:=cardinality(slots);if n=0 then return result;end if;
 owners:=array_fill(0,array[n]);choices:=array_fill(0,array[n]);
 for target in 1..n loop
  via:=array_fill(0,array[n]);queue:=array[target];visited:=array[target];head:=1;free_r:=0;
  while head<=cardinality(queue) and free_r=0 loop
   l:=queue[head];head:=head+1;
   for r in 1..n loop
    if via[r]=0 and (p_seeds[slots[l]-1]-1)%p_groups<>(opponents[r]-1)%p_groups then
     via[r]:=l;
     if owners[r]=0 then free_r:=r;exit;
     elsif not owners[r]=any(visited) then queue:=array_append(queue,owners[r]);visited:=array_append(visited,owners[r]);end if;
    end if;
   end loop;
  end loop;
  if free_r=0 then return p_seeds;end if;
  r:=free_r;
  while r<>0 loop l:=via[r];prior:=choices[l];choices[l]:=r;owners[r]:=l;r:=prior;end loop;
 end loop;
 for i in 1..n loop result[slots[i]]:=opponents[choices[i]];end loop;
 return result;
end $$;
revoke all on function competition_private.cross_group_seeds(int[],int,int) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION public.build_competition_group_programme(p_competition_id uuid, p_entry_order uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.club_competitions; g int; n int; k int; q int; cap int:=1; windows int; circle int[]; rotated int[];
 gi int; w int; j int; a int; b int; matchno int; rid uuid; mid uuid; rn int:=0; sz int; seeds int[]:=array[1]; nextseeds int[]; x int;
 previous uuid[]; current_ids uuid[]; sa uuid; sb uuid; ag int; bg int; ap int; bp int; ai uuid; bi uuid; byematch boolean;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501'; end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or exists(select 1 from public.competition_rounds where competition_id=c.id) then raise exception 'Select an unused group-stage draft'; end if;
 g:=(c.settings->>'group_count')::int;n:=(c.settings->>'group_size')::int;k:=(c.settings->>'qualifiers_per_group')::int;q:=g*k;
 if cardinality(p_entry_order) is distinct from g*n or (select count(*) from public.competition_entries where competition_id=c.id)<>g*n
 or (select count(distinct e) from unnest(p_entry_order) e)<>g*n
 or exists(select 1 from unnest(p_entry_order) e where not exists(select 1 from public.competition_entries where id=e and competition_id=c.id)) then raise exception 'Allocate every entry once; fill all configured groups'; end if;
 set constraints public.competition_entry_order_unique deferred;
 for j in 1..g*n loop update public.competition_entries set entry_order=j,group_number=(j-1)/n+1 where id=p_entry_order[j]; end loop;
 windows:=case when n%2=0 then n-1 else n end;
 for w in 1..windows loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage) values(c.id,rn,'Group match window '||w,'group') returning id into rid;
  matchno:=0;
  for gi in 1..g loop
   select array_agg(i order by i) into circle from generate_series(1,n+n%2) i;
   if w>1 then for x in 2..w loop circle:=array[circle[1],circle[cardinality(circle)]]||circle[2:cardinality(circle)-1]; end loop; end if;
   for j in 1..cardinality(circle)/2 loop
    a:=circle[j];b:=circle[cardinality(circle)-j+1];
    if a<=n and b<=n then
     matchno:=matchno+1;
     insert into public.competition_draw_matches(competition_id,round_id,match_number,group_number,side_a_kind,side_b_kind,side_a_entry_id,side_b_entry_id,challenger_entry_id)
     values(c.id,rid,matchno,gi,'entry','entry',p_entry_order[(gi-1)*n+a],p_entry_order[(gi-1)*n+b],p_entry_order[(gi-1)*n+a]);
    end if;
   end loop;
  end loop;
 end loop;
 if q=1 then return; end if;
 while cap<q loop cap:=cap*2;nextseeds:='{}';foreach x in array seeds loop nextseeds:=nextseeds||array[x,cap+1-x];end loop;seeds:=nextseeds;end loop;
 seeds:=competition_private.cross_group_seeds(seeds,g,q);
 sz:=cap;
 while sz>=2 loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage) values(c.id,rn,case sz when 2 then 'Final' when 4 then 'Semi-final' when 8 then 'Quarter-final' else 'Last '||sz end,'knockout') returning id into rid;
  current_ids:='{}';
  for j in 1..sz/2 loop
   ag:=null;bg:=null;ap:=null;bp:=null;sa:=null;sb:=null;byematch:=false;
   if sz=cap then
    a:=seeds[2*j-1];b:=seeds[2*j];
    if a<=q then ag:=(a-1)%g+1;ap:=(a-1)/g+1;end if;
    if b<=q then bg:=(b-1)%g+1;bp:=(b-1)/g+1;end if;
    byematch:=a>q or b>q;
   else sa:=previous[2*j-1];sb:=previous[2*j];end if;
   insert into public.competition_draw_matches(competition_id,round_id,match_number,side_a_kind,side_b_kind,side_a_source_id,side_b_source_id,side_a_group,side_b_group,side_a_position,side_b_position,status,scheduling_label)
   values(c.id,rid,j,case when sa is not null then 'winner' when ag is null then 'bye' else 'entry' end,case when sb is not null then 'winner' when bg is null then 'bye' else 'entry' end,sa,sb,ag,bg,ap,bp,case when byematch then 'bye' else 'to_be_arranged' end,case when sz=2 then coalesce(nullif(c.settings->>'final_label',''),'Finals Weekend — to be confirmed') else 'Date to be confirmed' end) returning id into mid;
   current_ids:=array_append(current_ids,mid);
  end loop;
  previous:=current_ids;sz:=sz/2;
 end loop;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),'programme_created',jsonb_build_object('groups',g,'group_size',n,'qualifiers',k,'order',p_entry_order));
end $function$;


-- Source: 20261226005533_competition_group_submission_guard.sql
CREATE OR REPLACE FUNCTION public.record_competition_group_result(p_match_id uuid, p_score_a integer, p_score_b integer, p_ends_a integer, p_ends_b integer, p_confirm boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.club_competitions; m public.competition_draw_matches; admin boolean;
begin
 p_confirm:=coalesce(p_confirm,false);
 select c0.* into c from public.club_competitions c0 join public.competition_draw_matches m0 on m0.competition_id=c0.id where m0.id=p_match_id for update of c0;
 select * into m from public.competition_draw_matches where id=p_match_id for update;
 admin:=coalesce(competition_private.can_manage(c.club_id),false);
 if auth.uid() is null or m.id is null or (not admin and not exists(select 1 from public.competition_entry_members em join public.club_memberships cm on cm.member_profile_id=em.member_profile_id join public.member_profiles mp on mp.id=em.member_profile_id where em.competition_id=c.id and em.entry_id in(m.side_a_entry_id,m.side_b_entry_id) and cm.club_id=c.club_id and cm.is_active and cm.role::text<>'guest' and mp.user_id=auth.uid())) then raise exception 'Only a drawn player or Club Admin may submit a result' using errcode='42501';end if;
 if p_confirm and not admin then raise exception 'Only a Club Admin may confirm results' using errcode='42501';end if;
 if m.group_number is null or c.status<>'published' or m.status in ('bye','completed') or m.side_a_entry_id is null or m.side_b_entry_id is null or p_score_a is null or p_score_b is null or p_ends_a is null or p_ends_b is null or least(p_score_a,p_score_b,p_ends_a,p_ends_b)<0 or p_ends_a+p_ends_b>coalesce((c.settings->>'ends')::int,18) then raise exception 'Enter shots and ends won for a published group match';end if;
 if p_confirm and (m.status<>'result_pending' or (m.score_a,m.score_b,m.ends_a,m.ends_b) is distinct from (p_score_a,p_score_b,p_ends_a,p_ends_b)) then raise exception 'Review the latest submitted result first';end if;
 if not p_confirm and m.status='result_pending' then raise exception 'This result is awaiting confirmation';end if;
 update public.competition_draw_matches set score_a=p_score_a,score_b=p_score_b,ends_a=p_ends_a,ends_b=p_ends_b,status=case when p_confirm then 'completed' else 'result_pending' end,proposed_winner_entry_id=case when p_score_a>p_score_b then m.side_a_entry_id when p_score_b>p_score_a then m.side_b_entry_id end,winner_entry_id=case when not p_confirm then null when p_score_a>p_score_b then m.side_a_entry_id when p_score_b>p_score_a then m.side_b_entry_id end where id=m.id;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail) values(c.id,auth.uid(),case when p_confirm then 'group_result_confirmed' else 'group_result_submitted' end,jsonb_build_object('match',m.id,'shots',array[p_score_a,p_score_b],'ends',array[p_ends_a,p_ends_b]));
end $function$;


-- Source: 20261226125647_mixed_competition_group_entries.sql
-- Mixed round-robin and direct knockout entrants; existing programmes unchanged.
create function public.save_competition_group_allocation(p_competition_id uuid,p_entry_order uuid[],p_group_numbers int[]) returns void
language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; g int; n int; j int; total int;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or exists(select 1 from public.competition_rounds where competition_id=c.id) then raise exception 'Only an unused group-stage draft can be allocated';end if;
 g:=(c.settings->>'group_count')::int;n:=(c.settings->>'group_size')::int;
 select count(*) into total from public.competition_entries where competition_id=c.id;
 if cardinality(p_entry_order) is distinct from total or cardinality(p_group_numbers) is distinct from total or total<g*n
 or array_lower(p_entry_order,1)<>1 or array_lower(p_group_numbers,1)<>1
 or (select count(distinct e) from unnest(p_entry_order)e)<>total
 or exists(select 1 from unnest(p_entry_order)e where not exists(select 1 from public.competition_entries where id=e and competition_id=c.id))
 or array_position(p_group_numbers,null) is not null or exists(select 1 from unnest(p_group_numbers)x where x<0 or x>g)
 or exists(select 1 from unnest(p_group_numbers)x where x>0 group by x having count(*)>n)
 then raise exception 'Tag each entry once, use valid groups, and do not exceed the group size';end if;
 set constraints public.competition_entry_order_unique deferred;
 for j in 1..total loop
  update public.competition_entries set entry_order=j,group_number=nullif(p_group_numbers[j],0) where id=p_entry_order[j];
 end loop;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail)
 values(c.id,auth.uid(),'allocation_saved',jsonb_build_object('order',p_entry_order,'groups',p_group_numbers));
end $$;
revoke all on function public.save_competition_group_allocation(uuid,uuid[],int[]) from public,anon;
grant execute on function public.save_competition_group_allocation(uuid,uuid[],int[]) to authenticated;

create function public.build_mixed_competition_group_programme(p_competition_id uuid,p_entry_order uuid[],p_group_numbers int[]) returns void
language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; g int; n int; k int; q int; cap int:=1; windows int; circle int[];
 gi int; w int; j int; a int; b int; matchno int; rid uuid; mid uuid; rn int:=0; sz int; seeds int[]:=array[1]; nextseeds int[]; x int;
 previous uuid[]; current_ids uuid[]; sa uuid; sb uuid; ag int; bg int; ap int; bp int; ai uuid; bi uuid; byematch boolean;
 group_ids uuid[]; slot_ids uuid[]:='{}'; slot_groups int[]:='{}'; slot_positions int[]:='{}'; seen int[]; e record;
begin
 -- Save and validate the submitted allocation in this same transaction.
 perform public.save_competition_group_allocation(p_competition_id,p_entry_order,p_group_numbers);
 select * into strict c from public.club_competitions where id=p_competition_id for update;
 g:=(c.settings->>'group_count')::int;n:=(c.settings->>'group_size')::int;k:=(c.settings->>'qualifiers_per_group')::int;
 for gi in 1..g loop
  if (select count(*) from public.competition_entries where competition_id=c.id and group_number=gi)<>n then raise exception 'Fill every round-robin group before creating the programme';end if;
 end loop;
 seen:=array_fill(0,array[g]);
 for e in select * from public.competition_entries where competition_id=c.id order by entry_order loop
  if e.group_number is null then
   slot_ids:=array_append(slot_ids,e.id);slot_groups:=array_append(slot_groups,null);slot_positions:=array_append(slot_positions,null);
  else
   gi:=e.group_number;seen[gi]:=seen[gi]+1;
   if seen[gi]<=k then
    slot_ids:=array_append(slot_ids,null);slot_groups:=array_append(slot_groups,gi);slot_positions:=array_append(slot_positions,seen[gi]);
   end if;
  end if;
 end loop;
 q:=cardinality(slot_ids);
 windows:=case when n%2=0 then n-1 else n end;
 for w in 1..windows loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage) values(c.id,rn,'Group match window '||w,'group') returning id into rid;
  matchno:=0;
  for gi in 1..g loop
   select array_agg(id order by entry_order) into group_ids from public.competition_entries where competition_id=c.id and group_number=gi;
   select array_agg(i order by i) into circle from generate_series(1,n+n%2)i;
   if w>1 then for x in 2..w loop circle:=array[circle[1],circle[cardinality(circle)]]||circle[2:cardinality(circle)-1];end loop;end if;
   for j in 1..cardinality(circle)/2 loop
    a:=circle[j];b:=circle[cardinality(circle)-j+1];
    if a<=n and b<=n then
     matchno:=matchno+1;
     insert into public.competition_draw_matches(competition_id,round_id,match_number,group_number,side_a_kind,side_b_kind,side_a_entry_id,side_b_entry_id,challenger_entry_id)
     values(c.id,rid,matchno,gi,'entry','entry',group_ids[a],group_ids[b],group_ids[a]);
    end if;
   end loop;
  end loop;
 end loop;
 while cap<q loop cap:=cap*2;nextseeds:='{}';foreach x in array seeds loop nextseeds:=nextseeds||array[x,cap+1-x];end loop;seeds:=nextseeds;end loop;
 sz:=cap;
 while sz>=2 loop
  rn:=rn+1;
  insert into public.competition_rounds(competition_id,round_number,name,stage)
  values(c.id,rn,case sz when 2 then 'Final' when 4 then 'Semi-final' when 8 then 'Quarter-final' else 'Last '||sz end,'knockout') returning id into rid;
  current_ids:='{}';
  for j in 1..sz/2 loop
   ag:=null;bg:=null;ap:=null;bp:=null;sa:=null;sb:=null;ai:=null;bi:=null;byematch:=false;
   if sz=cap then
    a:=seeds[2*j-1];b:=seeds[2*j];
    if a<=q then ai:=slot_ids[a];ag:=slot_groups[a];ap:=slot_positions[a];end if;
    if b<=q then bi:=slot_ids[b];bg:=slot_groups[b];bp:=slot_positions[b];end if;
    byematch:=a>q or b>q;
   else
    sa:=previous[2*j-1];sb:=previous[2*j];
    select winner_entry_id into ai from public.competition_draw_matches where id=sa and status='bye';
    select winner_entry_id into bi from public.competition_draw_matches where id=sb and status='bye';
   end if;
   insert into public.competition_draw_matches(competition_id,round_id,match_number,side_a_kind,side_b_kind,side_a_source_id,side_b_source_id,side_a_entry_id,side_b_entry_id,challenger_entry_id,side_a_group,side_b_group,side_a_position,side_b_position,status,winner_entry_id,scheduling_label)
   values(c.id,rid,j,case when sa is not null then 'winner' when ag is not null or ai is not null then 'entry' else 'bye' end,
    case when sb is not null then 'winner' when bg is not null or bi is not null then 'entry' else 'bye' end,
    sa,sb,ai,bi,ai,ag,bg,ap,bp,case when byematch then 'bye' else 'to_be_arranged' end,
    case when byematch then coalesce(ai,bi) end,
    case when sz=2 then coalesce(nullif(c.settings->>'final_label',''),'Finals Weekend — to be confirmed') else 'Date to be confirmed' end) returning id into mid;
   current_ids:=array_append(current_ids,mid);
  end loop;
  previous:=current_ids;sz:=sz/2;
 end loop;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail)
 values(c.id,auth.uid(),'mixed_programme_created',jsonb_build_object('groups',g,'group_size',n,'qualifiers',k,'order',p_entry_order,'allocation',p_group_numbers,'knockout_entries',q));
end $$;
revoke all on function public.build_mixed_competition_group_programme(uuid,uuid[],int[]) from public,anon;
grant execute on function public.build_mixed_competition_group_programme(uuid,uuid[],int[]) to authenticated;


-- Source: 20261226125950_mixed_group_allocation_array_guards.sql
CREATE OR REPLACE FUNCTION public.save_competition_group_allocation(p_competition_id uuid, p_entry_order uuid[], p_group_numbers integer[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.club_competitions; g int; n int; j int; total int;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 if c.structure<>'groups_knockout' or c.status<>'draft' or exists(select 1 from public.competition_rounds where competition_id=c.id) then raise exception 'Only an unused group-stage draft can be allocated';end if;
 g:=(c.settings->>'group_count')::int;n:=(c.settings->>'group_size')::int;
 select count(*) into total from public.competition_entries where competition_id=c.id;
 if cardinality(p_entry_order) is distinct from total or cardinality(p_group_numbers) is distinct from total or total<g*n
 or array_ndims(p_entry_order) is distinct from 1 or array_ndims(p_group_numbers) is distinct from 1
 or array_lower(p_entry_order,1)<>1 or array_lower(p_group_numbers,1)<>1
 or (select count(distinct e) from unnest(p_entry_order)e)<>total
 or exists(select 1 from unnest(p_entry_order)e where not exists(select 1 from public.competition_entries where id=e and competition_id=c.id))
 or array_position(p_group_numbers,null) is not null or exists(select 1 from unnest(p_group_numbers)x where x<0 or x>g)
 or exists(select 1 from unnest(p_group_numbers)x where x>0 group by x having count(*)>n)
 then raise exception 'Tag each entry once, use valid groups, and do not exceed the group size';end if;
 set constraints public.competition_entry_order_unique deferred;
 for j in 1..total loop
  update public.competition_entries set entry_order=j,group_number=nullif(p_group_numbers[j],0) where id=p_entry_order[j];
 end loop;
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail)
 values(c.id,auth.uid(),'allocation_saved',jsonb_build_object('order',p_entry_order,'groups',p_group_numbers));
end $function$;
-- Source: 20261226143642_competition_group_qualification_undo.sql
-- Close unused group games after all qualifiers are confirmed, with audited undo.
alter table public.competition_draw_matches drop constraint competition_draw_matches_status_check;
alter table public.competition_draw_matches add constraint competition_draw_matches_status_check
 check(status in ('to_be_arranged','bye','result_pending','completed','not_required'));
alter table public.competition_draw_matches add column not_required_reason text;
alter table public.competition_draw_matches add constraint competition_group_not_required_check
 check(status<>'not_required' or (group_number is not null and fixture_id is null and score_a is null and score_b is null and ends_a is null and ends_b is null));

create function competition_private.sync_group_match_requirement(p_competition_id uuid,p_group int) returns void
language plpgsql security definer set search_path='' as $$
declare k int; closed boolean; changed uuid[];
begin
 select (settings->>'qualifiers_per_group')::int into k from public.club_competitions where id=p_competition_id and structure='groups_knockout';
 if k is null then return;end if;
 select count(*)=k into closed from public.competition_group_qualifiers where competition_id=p_competition_id and group_number=p_group;
 if closed then
  with updated as (
   update public.competition_draw_matches set status='not_required',not_required_reason='All group qualifiers confirmed by Club Admin'
   where competition_id=p_competition_id and group_number=p_group and status='to_be_arranged' and fixture_id is null
    and score_a is null and score_b is null and ends_a is null and ends_b is null returning id)
  select array_agg(id) into changed from updated;
 else
  with updated as (
   update public.competition_draw_matches set status='to_be_arranged',not_required_reason=null
   where competition_id=p_competition_id and group_number=p_group and status='not_required' returning id)
  select array_agg(id) into changed from updated;
 end if;
 if changed is not null and auth.uid() is not null then
  insert into public.competition_group_events(competition_id,actor_user_id,action,detail)
  values(p_competition_id,auth.uid(),case when closed then 'group_matches_not_required' else 'group_matches_restored' end,
   jsonb_build_object('group',p_group,'matches',changed));
 end if;
end $$;
revoke all on function competition_private.sync_group_match_requirement(uuid,int) from public,anon,authenticated;

create function competition_private.group_qualification_requirement_trigger() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then perform competition_private.sync_group_match_requirement(old.competition_id,old.group_number);return old;end if;
 perform competition_private.sync_group_match_requirement(new.competition_id,new.group_number);return new;
end $$;
revoke all on function competition_private.group_qualification_requirement_trigger() from public,anon,authenticated;
create trigger group_qualification_match_requirement after insert or delete on public.competition_group_qualifiers
 for each row execute function competition_private.group_qualification_requirement_trigger();

create function competition_private.guard_not_required_group_match() returns trigger
language plpgsql security definer set search_path='' as $$
declare k int; closed boolean;
begin
 if new.status='not_required' or (tg_op='UPDATE' and old.status='not_required') then
  select (settings->>'qualifiers_per_group')::int into k from public.club_competitions where id=new.competition_id and structure='groups_knockout';
  select count(*)=k into closed from public.competition_group_qualifiers where competition_id=new.competition_id and group_number=new.group_number;
  if new.status='not_required' then
   if not coalesce(closed,false) then raise exception 'Confirm all group qualifiers before marking a match not required';end if;
  elsif coalesce(closed,false) or new.status<>'to_be_arranged' or new.fixture_id is not null or new.score_a is not null or new.score_b is not null or new.ends_a is not null or new.ends_b is not null then
   raise exception 'Undo the group qualification before arranging or scoring this match';
  end if;
 end if;
 return new;
end $$;
revoke all on function competition_private.guard_not_required_group_match() from public,anon,authenticated;
create trigger guard_not_required_group_match before insert or update on public.competition_draw_matches
 for each row execute function competition_private.guard_not_required_group_match();

create function public.undo_competition_group_qualification(p_competition_id uuid,p_group int,p_reason text) returns void
language plpgsql security definer set search_path='' as $$
declare c public.club_competitions; before_choices jsonb;
begin
 select * into c from public.club_competitions where id=p_competition_id for update;
 if not found or not competition_private.can_manage(c.club_id) then raise exception 'Club administrator access required' using errcode='42501';end if;
 if c.structure<>'groups_knockout' or p_group is null or p_group not between 1 and (c.settings->>'group_count')::int or length(btrim(coalesce(p_reason,'')))<5 then raise exception 'Choose a group and give a reason for undoing qualification';end if;
 select jsonb_agg(to_jsonb(q)) into before_choices from public.competition_group_qualifiers q where competition_id=c.id and group_number=p_group;
 if before_choices is null then raise exception 'This group has no confirmed qualifiers';end if;
 if exists(select 1 from public.competition_draw_matches where competition_id=c.id and group_number is null and (fixture_id is not null or status in ('result_pending','completed'))) then raise exception 'A later knockout match is booked or played. Resolve that match before undoing qualification';end if;
 delete from public.competition_group_qualifiers where competition_id=c.id and group_number=p_group;
 update public.competition_draw_matches set side_a_entry_id=null,challenger_entry_id=null where competition_id=c.id and side_a_group=p_group;
 update public.competition_draw_matches set side_b_entry_id=null where competition_id=c.id and side_b_group=p_group;
 update public.competition_draw_matches set winner_entry_id=coalesce(side_a_entry_id,side_b_entry_id) where competition_id=c.id and status='bye';
 update public.competition_draw_matches d set side_a_entry_id=s.winner_entry_id from public.competition_draw_matches s where d.competition_id=c.id and d.side_a_source_id=s.id and s.status='bye';
 update public.competition_draw_matches d set side_b_entry_id=s.winner_entry_id from public.competition_draw_matches s where d.competition_id=c.id and d.side_b_source_id=s.id and s.status='bye';
 insert into public.competition_group_events(competition_id,actor_user_id,action,detail)
 values(c.id,auth.uid(),'qualification_undone',jsonb_build_object('group',p_group,'before',before_choices,'reason',btrim(p_reason)));
end $$;
revoke all on function public.undo_competition_group_qualification(uuid,int,text) from public,anon;
grant execute on function public.undo_competition_group_qualification(uuid,int,text) to authenticated;

-- Bring already-confirmed groups into the same state. Never cancel a booking,
-- remove a pending submission or overwrite a completed result.
do $$ declare r record;begin
 for r in select distinct competition_id,group_number from public.competition_group_qualifiers loop
  perform competition_private.sync_group_match_requirement(r.competition_id,r.group_number);
 end loop;
end $$;


-- Source: 20261207223309_simple_diary_absences.sql

create schema diary_absence_private;
revoke all on schema diary_absence_private from public,anon,authenticated;
create table diary_absence_private.periods(id uuid primary key default gen_random_uuid(),member_id uuid not null references public.member_profiles(id),from_date date not null,to_date date not null,cancelled_at timestamptz,revision integer not null default 1,updated_at timestamptz not null default now(),check(to_date>=from_date));
create index on diary_absence_private.periods(member_id,from_date,to_date) where cancelled_at is null;
create table diary_absence_private.audit(id uuid primary key default gen_random_uuid(),member_id uuid not null references public.member_profiles(id),actor_id uuid references public.member_profiles(id),action text not null,fixture_id uuid references public.fixtures(id) on delete set null,before_value jsonb,after_value jsonb,created_at timestamptz not null default now());
create table diary_absence_private.selection_exceptions(fixture_id uuid references public.fixtures(id) on delete cascade,member_id uuid references public.member_profiles(id),token text not null,primary key(fixture_id,member_id));
create table diary_absence_private.booking_exceptions(member_id uuid references public.member_profiles(id),start_at timestamptz,end_at timestamptz,token text not null,expires_at timestamptz not null,primary key(member_id,start_at,end_at));
alter table diary_absence_private.periods enable row level security;
alter table diary_absence_private.audit enable row level security;
alter table diary_absence_private.selection_exceptions enable row level security;
alter table diary_absence_private.booking_exceptions enable row level security;
revoke all on all tables in schema diary_absence_private from public,anon,authenticated;
create policy no_client_access on diary_absence_private.periods for all to authenticated using(false) with check(false);
create policy no_client_access on diary_absence_private.audit for all to authenticated using(false) with check(false);
create policy no_client_access on diary_absence_private.selection_exceptions for all to authenticated using(false) with check(false);
create policy no_client_access on diary_absence_private.booking_exceptions for all to authenticated using(false) with check(false);

create function diary_absence_private.enabled(p_member uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.member_profiles where id=p_member and not is_captain_managed);
$$;
create function diary_absence_private.matches(p_member uuid,p_start timestamptz,p_end timestamptz) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'from_date',a.from_date,'to_date',a.to_date,'revision',a.revision) order by a.id),'[]')
 from diary_absence_private.periods a where a.member_id=p_member and a.cancelled_at is null and diary_absence_private.enabled(p_member)
 and p_start<((a.to_date+1)::timestamp at time zone 'Europe/London') and coalesce(p_end,p_start+interval '2 hours')>(a.from_date::timestamp at time zone 'Europe/London');
$$;
create function diary_absence_private.token(p_member uuid,p_start timestamptz,p_end timestamptz) returns text language sql stable security definer set search_path='' as $$
 select md5(jsonb_build_object('member',p_member,'start',p_start,'end',p_end,'dates',diary_absence_private.matches(p_member,p_start,p_end))::text);
$$;
create function diary_absence_private.can_select(p_fixture uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (public.is_app_superuser() or exists(select 1 from public.fixtures f join public.club_memberships cm on cm.club_id=f.club_id where f.id=p_fixture and cm.member_profile_id=public.my_member_profile_id() and cm.is_active and cm.role::text<>'guest' and (public.can_manage_team_selection(f.id) or cm.member_profile_id in(f.captain_member_profile_id,f.vice_captain_member_profile_id))));
$$;
create function diary_absence_private.assert_selection(p_fixture uuid,p_member uuid) returns void language plpgsql security definer set search_path='' as $$
declare f public.fixtures;
begin
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||p_member,0));
 select * into f from public.fixtures where id=p_fixture;
 if jsonb_array_length(diary_absence_private.matches(p_member,f.start_at,f.end_at))>0 and not exists(select 1 from diary_absence_private.selection_exceptions e where e.fixture_id=p_fixture and e.member_id=p_member and e.token=diary_absence_private.token(p_member,f.start_at,f.end_at)) then
 raise exception 'This player has recorded an absence on this date. The captain must confirm whether to include them.' using errcode='23514';end if;
end $$;
create function diary_absence_private.mark_unavailable(p_member uuid,p_fixture uuid default null) returns void language plpgsql security definer set search_path='' as $$
begin
 insert into public.fixture_rsvps(fixture_id,member_profile_id,status,responded_at)
 select f.id,p_member,'no',now() from public.fixtures f join public.club_memberships cm on cm.club_id=f.club_id and cm.member_profile_id=p_member and cm.is_active and cm.role::text<>'guest'
 where (p_fixture is null or f.id=p_fixture) and f.cancelled_at is null and f.archived_at is null and coalesce(f.end_at,f.start_at+interval '2 hours')>now()
 and (f.requires_rsvp or f.team_id is not null or exists(select 1 from public.fixture_rsvps r where r.fixture_id=f.id and r.member_profile_id=p_member))
 and (f.team_id is null or exists(select 1 from public.team_members tm where tm.team_id=f.team_id and tm.member_profile_id=p_member and tm.is_active))
 and jsonb_array_length(diary_absence_private.matches(p_member,f.start_at,f.end_at))>0
 on conflict(fixture_id,member_profile_id) do update set status='no',responded_at=excluded.responded_at where fixture_rsvps.status<>'no';
end $$;

create function public.get_my_diary_absences() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare mid uuid:=public.my_member_profile_id();
begin
 if auth.uid() is null or mid is null then raise exception 'Sign in to record your dates' using errcode='42501';end if;
 return jsonb_build_object('enabled',diary_absence_private.enabled(mid),'periods',coalesce((select jsonb_agg(jsonb_build_object('id',id,'from_date',from_date,'to_date',to_date,'revision',revision) order by from_date) from diary_absence_private.periods where member_id=mid and cancelled_at is null),'[]'));
end $$;
create function public.save_my_diary_absence(p_from date,p_to date,p_id uuid default null,p_revision integer default null,p_remove boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare mid uuid:=public.my_member_profile_id();oldrow diary_absence_private.periods;newrow diary_absence_private.periods;aid uuid:=coalesce(p_id,gen_random_uuid());selected_count integer;
begin
 if auth.uid() is null or mid is null or not diary_absence_private.enabled(mid) or not exists(select 1 from public.club_memberships where member_profile_id=mid and is_active and role::text<>'guest') then raise exception 'Active ordinary membership required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||mid,0));
 if p_id is not null then select * into oldrow from diary_absence_private.periods where id=p_id and member_id=mid for update;
 if not found or oldrow.cancelled_at is not null or oldrow.revision is distinct from p_revision then raise exception 'These dates changed. Please refresh and try again.';end if;end if;
 if p_remove and p_id is null then raise exception 'Choose dates to remove';end if;
 if not p_remove and (p_from is null or p_to is null or p_to<p_from or p_from<date '2000-01-01' or p_to>current_date+3660) then raise exception 'Choose the first and last day away';end if;
 if p_remove then update diary_absence_private.periods set cancelled_at=now(),revision=revision+1,updated_at=now() where id=aid returning * into newrow;
 elsif p_id is null then insert into diary_absence_private.periods(id,member_id,from_date,to_date) values(aid,mid,p_from,p_to) returning * into newrow;
 else update diary_absence_private.periods set from_date=p_from,to_date=p_to,revision=revision+1,updated_at=now() where id=aid returning * into newrow;end if;
 insert into diary_absence_private.audit(member_id,actor_id,action,before_value,after_value) values(mid,mid,case when p_remove then 'removed' when p_id is null then 'added' else 'changed' end,to_jsonb(oldrow),to_jsonb(newrow));
 if not p_remove then perform diary_absence_private.mark_unavailable(mid);end if;
 select count(distinct f.id) into selected_count from public.fixtures f join public.team_selections ts on ts.fixture_id=f.id join public.team_selection_members tm on tm.team_selection_id=ts.id and tm.member_profile_id=mid and tm.is_selected where f.cancelled_at is null and coalesce(f.end_at,f.start_at+interval '2 hours')>now() and jsonb_array_length(diary_absence_private.matches(mid,f.start_at,f.end_at))>0;
 return jsonb_build_object('saved',true,'id',aid,'selected_fixtures',selected_count);
end $$;
create function public.fixture_diary_absences(p_fixture uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare f public.fixtures;r jsonb;
begin
 if not diary_absence_private.can_select(p_fixture) then raise exception 'Captain or selector access required' using errcode='42501';end if;
 select * into f from public.fixtures where id=p_fixture;
 select coalesce(jsonb_agg(jsonb_build_object('member_id',mp.id,'name',coalesce(mp.display_name,concat_ws(' ',mp.first_name,mp.last_name)),'dates',diary_absence_private.matches(mp.id,f.start_at,f.end_at),'token',diary_absence_private.token(mp.id,f.start_at,f.end_at),
 'included',exists(select 1 from diary_absence_private.selection_exceptions e where e.fixture_id=f.id and e.member_id=mp.id and e.token=diary_absence_private.token(mp.id,f.start_at,f.end_at)))),'[]') into r
 from public.member_profiles mp join public.club_memberships cm on cm.member_profile_id=mp.id and cm.club_id=f.club_id and cm.is_active and cm.role::text<>'guest'
 where not mp.is_captain_managed and jsonb_array_length(diary_absence_private.matches(mp.id,f.start_at,f.end_at))>0;
 return r;
end $$;
create function public.include_diary_absent_player(p_fixture uuid,p_member uuid,p_token text) returns void language plpgsql security definer set search_path='' as $$
declare f public.fixtures;
begin
 if not diary_absence_private.can_select(p_fixture) then raise exception 'Captain or selector access required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||p_member,0));
 select * into f from public.fixtures where id=p_fixture;
 if not exists(select 1 from public.club_memberships where club_id=f.club_id and member_profile_id=p_member and is_active and role::text<>'guest') then raise exception 'Player is not an active club member';end if;
 if p_token is distinct from diary_absence_private.token(p_member,f.start_at,f.end_at) then raise exception 'Absence dates changed. Please check again.';end if;
 if jsonb_array_length(diary_absence_private.matches(p_member,f.start_at,f.end_at))=0 then return;end if;
 insert into diary_absence_private.selection_exceptions values(p_fixture,p_member,p_token) on conflict(fixture_id,member_id) do update set token=excluded.token;
 insert into diary_absence_private.audit(member_id,actor_id,action,fixture_id,after_value) values(p_member,public.my_member_profile_id(),'captain_included',p_fixture,diary_absence_private.matches(p_member,f.start_at,f.end_at));
end $$;
create function public.check_my_diary_booking(p_start timestamptz,p_end timestamptz,p_allow boolean default false,p_token text default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare mid uuid:=public.my_member_profile_id();dates jsonb;t text;
begin
 if auth.uid() is null or mid is null then raise exception 'Sign in required' using errcode='42501';end if;
 if p_start is null or p_end is null or p_end<=p_start then raise exception 'Invalid fixture time';end if;
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||mid,0));
 dates:=diary_absence_private.matches(mid,p_start,p_end);t:=diary_absence_private.token(mid,p_start,p_end);
 if p_allow then
 if p_token is distinct from t then raise exception 'Absence dates changed. Please check again.';end if;
 insert into diary_absence_private.booking_exceptions values(mid,p_start,p_end,t,now()+interval '15 minutes') on conflict(member_id,start_at,end_at) do update set token=excluded.token,expires_at=excluded.expires_at;
 insert into diary_absence_private.audit(member_id,actor_id,action,after_value) values(mid,mid,'booking_override',jsonb_build_object('start_at',p_start,'end_at',p_end,'dates',dates));
 end if;
 return jsonb_build_object('dates',dates,'token',t);
end $$;

create function diary_absence_private.guard_selection() returns trigger language plpgsql security definer set search_path='' as $$
declare fid uuid;r record;
begin
 if tg_table_name='team_selection_members' then
 if new.is_selected and (tg_op='INSERT' or not old.is_selected or new.role is distinct from old.role or new.member_profile_id is distinct from old.member_profile_id or new.team_selection_id is distinct from old.team_selection_id or (new.acceptance::text='accepted' and old.acceptance::text is distinct from 'accepted')) then
 select fixture_id into fid from public.team_selections where id=new.team_selection_id;perform diary_absence_private.assert_selection(fid,new.member_profile_id);end if;
 elsif tg_table_name='fixture_rsvps' then
 if new.status in('yes','maybe') then perform diary_absence_private.assert_selection(new.fixture_id,new.member_profile_id);end if;
 elsif tg_table_name='fixture_rink_assignments' then
 if new.member_profile_id is not null then perform diary_absence_private.assert_selection(new.fixture_id,new.member_profile_id);end if;
 elsif tg_table_name='team_selections' then
 if new.status::text='published' and (tg_op='INSERT' or old.status::text is distinct from 'published') then
 for r in select member_profile_id from public.team_selection_members where team_selection_id=new.id and is_selected loop perform diary_absence_private.assert_selection(new.fixture_id,r.member_profile_id);end loop;end if;
 end if;return new;
end $$;
create trigger diary_absence_selection before insert or update on public.team_selection_members for each row execute function diary_absence_private.guard_selection();
create trigger diary_absence_signup before insert or update on public.fixture_rsvps for each row execute function diary_absence_private.guard_selection();
create trigger diary_absence_assignment before insert or update on public.fixture_rink_assignments for each row execute function diary_absence_private.guard_selection();
create trigger diary_absence_publication before insert or update on public.team_selections for each row execute function diary_absence_private.guard_selection();
create function diary_absence_private.guard_booking() returns trigger language plpgsql security definer set search_path='' as $$
declare mid uuid:=public.my_member_profile_id();r record;
begin
 if tg_op='UPDATE' and new.start_at is not distinct from old.start_at and new.end_at is not distinct from old.end_at then return new;end if;
 if tg_when='BEFORE' then
 if mid is not null then
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||mid,0));
 if jsonb_array_length(diary_absence_private.matches(mid,new.start_at,new.end_at))>0 and not exists(select 1 from diary_absence_private.booking_exceptions e where e.member_id=mid and e.start_at=new.start_at and e.end_at=new.end_at and e.expires_at>now() and e.token=diary_absence_private.token(mid,new.start_at,new.end_at)) then
 raise exception 'You have recorded an absence on this date. Choose Create anyway and check your absence dates.' using errcode='23514';end if;end if;
 else
 if mid is not null and exists(select 1 from diary_absence_private.booking_exceptions e where e.member_id=mid and e.start_at=new.start_at and e.end_at=new.end_at and e.expires_at>now() and e.token=diary_absence_private.token(mid,new.start_at,new.end_at)) then
 insert into diary_absence_private.selection_exceptions values(new.id,mid,diary_absence_private.token(mid,new.start_at,new.end_at)) on conflict(fixture_id,member_id) do update set token=excluded.token;end if;
 for r in select distinct a.member_id from diary_absence_private.periods a join public.club_memberships cm on cm.member_profile_id=a.member_id and cm.club_id=new.club_id and cm.is_active where a.cancelled_at is null and diary_absence_private.enabled(a.member_id) loop perform diary_absence_private.mark_unavailable(r.member_id,new.id);end loop;
 end if;return new;
end $$;
create trigger diary_absence_booking_check before insert or update of start_at,end_at on public.fixtures for each row execute function diary_absence_private.guard_booking();
create trigger diary_absence_booking_apply after insert or update of start_at,end_at on public.fixtures for each row execute function diary_absence_private.guard_booking();
create function public.my_diary_absence_dates(p_start timestamptz,p_end timestamptz) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or public.my_member_profile_id() is null then raise exception 'Sign in required' using errcode='42501';end if;
 return diary_absence_private.matches(public.my_member_profile_id(),p_start,p_end);
end $$;
revoke all on function public.my_diary_absence_dates(timestamptz,timestamptz) from public,anon;
grant execute on function public.my_diary_absence_dates(timestamptz,timestamptz) to authenticated;
-- Preserve the existing availability conflict workflow; add an early personal-away check.
do $$ declare src text;begin
 select pg_get_functiondef('public.set_my_fixture_availability(uuid,text,text)'::regprocedure) into src;
 if position('if not public.my_fixture_availability_stage(p_fixture)' in src)=0 then raise exception 'Availability definition changed; review integration';end if;
 src:=replace(src,'if not public.my_fixture_availability_stage(p_fixture)', $r$if p_status in ('yes','maybe') and jsonb_array_length(diary_absence_private.matches(member_id,target.start_at,target.end_at))>0 then
 return jsonb_build_object('saved',false,'away',true,'dates',diary_absence_private.matches(member_id,target.start_at,target.end_at));end if;
 if not public.my_fixture_availability_stage(p_fixture)$r$);
 -- This existing function is invoker; a narrow public self-check is used rather than giving private schema access.
 src:=replace(src,'jsonb_array_length(diary_absence_private.matches(member_id,target.start_at,target.end_at))','jsonb_array_length(public.my_diary_absence_dates(target.start_at,target.end_at))');
 src:=replace(src,'diary_absence_private.matches(member_id,target.start_at,target.end_at)','public.my_diary_absence_dates(target.start_at,target.end_at)');
 execute src;
end $$;
revoke all on all functions in schema diary_absence_private from public,anon,authenticated;
revoke all on function public.get_my_diary_absences(),public.save_my_diary_absence(date,date,uuid,integer,boolean),public.fixture_diary_absences(uuid),public.include_diary_absent_player(uuid,uuid,text),public.check_my_diary_booking(timestamptz,timestamptz,boolean,text) from public,anon;
grant execute on function public.get_my_diary_absences(),public.save_my_diary_absence(date,date,uuid,integer,boolean),public.fixture_diary_absences(uuid),public.include_diary_absent_player(uuid,uuid,text),public.check_my_diary_booking(timestamptz,timestamptz,boolean,text) to authenticated;


-- Source: 20261207224423_diary_absence_new_memberships.sql

-- Joining a team or club after recording away dates must also populate unavailability.
create function diary_absence_private.membership_changed() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.is_active and diary_absence_private.enabled(new.member_profile_id) then perform diary_absence_private.mark_unavailable(new.member_profile_id);end if;
 return new;
end $$;
revoke all on function diary_absence_private.membership_changed() from public,anon,authenticated;
create trigger diary_absence_new_team after insert or update of is_active on public.team_members for each row execute function diary_absence_private.membership_changed();
create trigger diary_absence_new_club after insert or update of is_active on public.club_memberships for each row execute function diary_absence_private.membership_changed();
do $$ declare src text;begin
 select pg_get_functiondef('diary_absence_private.mark_unavailable(uuid,uuid)'::regprocedure) into src;
 src:=replace(src,'begin', $r$begin
 if not exists(select 1 from diary_absence_private.periods where member_id=p_member and cancelled_at is null and to_date>=(now() at time zone 'Europe/London')::date) then return;end if;$r$);execute src;
end $$;


-- Source: 20261207224901_diary_absence_fixture_moves.sql

-- An administrator moving a club fixture need not be playing it. Recalculate
-- unavailable players on the new date; only creating a fixture needs the creator warning.
do $$ declare src text;begin
 select pg_get_functiondef('diary_absence_private.guard_booking()'::regprocedure) into src;
 if position('if tg_when=''BEFORE'' then' in src)=0 then raise exception 'Booking guard changed; review';end if;
 src:=replace(src,'if tg_when=''BEFORE'' then', 'if tg_when=''BEFORE'' then if tg_op=''UPDATE'' then return new;end if;');execute src;
end $$;


-- Source: 20261207225841_diary_absence_pool_inclusion.sql
create or replace function diary_absence_private.included(p_fixture uuid,p_member uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select diary_absence_private.can_select(p_fixture) and exists(
 select 1 from public.fixtures f join diary_absence_private.selection_exceptions e
 on e.fixture_id=f.id and e.member_id=p_member
 where f.id=p_fixture and jsonb_array_length(diary_absence_private.matches(p_member,f.start_at,f.end_at))>0
 and e.token=diary_absence_private.token(p_member,f.start_at,f.end_at));
$$;
revoke all on function diary_absence_private.included(uuid,uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION fixture_pool_private.add_members_reviewed(p_fixture_id uuid, p_member_profile_ids uuid[], p_override_unavailable boolean, p_confirm_declined boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  fixture public.fixtures%rowtype;
  is_admin boolean;
  member_id uuid;
begin
  if auth.uid() is null or not public.can_manage_fixture(p_fixture_id) then
    raise exception 'You do not have permission to add players to this fixture.' using errcode='42501';
  end if;
  select * into fixture from public.fixtures where id=p_fixture_id for update;
  if not found or fixture.cancelled_at is not null or fixture.archived_at is not null then
    raise exception 'This fixture is no longer available for team changes.';
  end if;
  if fixture.team_id is not null or not exists(select 1 from public.competition_types ct
    where ct.id=fixture.competition_type_id and ct.selection_mode='rsvp' and ct.uses_rinks) then
    raise exception 'This action is only for RSVP match pools.';
  end if;
  if p_member_profile_ids is null or cardinality(p_member_profile_ids) not between 1 and 100 then
    raise exception 'Choose between one and 100 members.';
  end if;
  if exists(select 1 from unnest(p_member_profile_ids) m(id) where id is null or not exists(
    select 1 from public.club_memberships cm where cm.club_id=fixture.club_id
    and cm.member_profile_id=m.id and cm.is_active and cm.role::text<>'guest')) then
    raise exception 'Every added player must be an active club member.' using errcode='42501';
  end if;
  is_admin := exists(select 1 from public.app_superusers s where s.user_id=auth.uid())
    or exists(select 1 from public.club_memberships cm where cm.club_id=fixture.club_id
      and cm.member_profile_id=public.my_member_profile_id() and cm.is_active and cm.role::text='admin');
  if coalesce(p_override_unavailable,false) and not is_admin then
    raise exception 'Only a club admin can override Not available.' using errcode='42501';
  end if;
  if not coalesce(p_override_unavailable,false) and exists(select 1 from public.fixture_rsvps r
    where r.fixture_id=p_fixture_id and r.member_profile_id=any(p_member_profile_ids) and r.status::text='no'
    and not diary_absence_private.included(p_fixture_id,r.member_profile_id)) then
    raise exception 'A selected member previously answered Not available. A club admin must confirm an override before adding them to the pool.';
  end if;
  -- Serialize and validate the declined responses before changing the pool.
  perform 1 from public.team_selection_members m join public.team_selections s on s.id=m.team_selection_id
    where s.fixture_id=p_fixture_id and m.member_profile_id=any(p_member_profile_ids) for update of m;
  if exists(select 1 from public.team_selection_members m join public.team_selections s on s.id=m.team_selection_id
    where s.fixture_id=p_fixture_id and m.member_profile_id=any(p_member_profile_ids) and m.acceptance='declined'
      and (m.is_selected or exists(select 1 from public.fixture_rink_assignments a join public.fixture_rinks r on r.id=a.fixture_rink_id
        where r.fixture_id=p_fixture_id and a.member_profile_id=m.member_profile_id))) then
    raise exception 'Remove the declined player from the team before returning them to the pool.';
  end if;
  if not coalesce(p_confirm_declined,false) and exists(select 1 from public.team_selection_members m join public.team_selections s on s.id=m.team_selection_id
    where s.fixture_id=p_fixture_id and m.member_profile_id=any(p_member_profile_ids) and m.acceptance='declined') then
    raise exception 'A player previously declined team selection. Refresh and confirm before adding them back to the pool.';
  end if;
  if coalesce(p_confirm_declined,false) then
    -- The audit journal retains the previous decline; this is not acceptance.
    update public.team_selection_members m set acceptance='pending',responded_at=null,acceptance_by=null
      from public.team_selections s where s.id=m.team_selection_id and s.fixture_id=p_fixture_id
      and m.member_profile_id=any(p_member_profile_ids) and not m.is_selected and m.acceptance='declined';
  end if;
  foreach member_id in array p_member_profile_ids loop
    insert into public.fixture_rsvps(fixture_id,member_profile_id,status)
      values(p_fixture_id,member_id,'maybe') on conflict(fixture_id,member_profile_id) do nothing;
    if coalesce(p_override_unavailable,false) or diary_absence_private.included(p_fixture_id,member_id) then
      update public.fixture_rsvps set status='maybe',responded_at=now()
        where fixture_id=p_fixture_id and member_profile_id=member_id and status::text='no';
    end if;
  end loop;
  -- Catch a concurrent member response without silently reversing it.
  if exists(select 1 from public.fixture_rsvps r where r.fixture_id=p_fixture_id
    and r.member_profile_id=any(p_member_profile_ids) and r.status::text='no'
    and not diary_absence_private.included(p_fixture_id,r.member_profile_id)) then
    raise exception 'Availability changed while adding players. Refresh and try again.' using errcode='40001';
  end if;
  return jsonb_build_object('pool_updated',true);
end;
$function$;