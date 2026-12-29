-- Captured from production before promotion. Restore only after reviewing any later changes.
CREATE OR REPLACE FUNCTION competition_private.queue_round_ready()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.club_competitions; e uuid; s jsonb; total int; missing int; eligible int;
begin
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
    where r.fixture_id=p_fixture_id and r.member_profile_id=any(p_member_profile_ids) and r.status::text='no') then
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
    if coalesce(p_override_unavailable,false) then
      update public.fixture_rsvps set status='maybe',responded_at=now()
        where fixture_id=p_fixture_id and member_profile_id=member_id and status::text='no';
    end if;
  end loop;
  -- Catch a concurrent member response without silently reversing it.
  if exists(select 1 from public.fixture_rsvps r where r.fixture_id=p_fixture_id
    and r.member_profile_id=any(p_member_profile_ids) and r.status::text='no') then
    raise exception 'Availability changed while adding players. Refresh and try again.' using errcode='40001';
  end if;
  return jsonb_build_object('pool_updated',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_my_fixture_availability(p_fixture uuid, p_status text, p_confirmation text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 member_id uuid; target public.fixtures%rowtype; target_end timestamptz;
 target_uses_rinks boolean; peers jsonb := '[]'; conflicts jsonb; token text; chosen jsonb; changes jsonb := '[]'; peer record;
begin
 if auth.uid() is null then raise exception 'Sign in to respond' using errcode='42501'; end if;
 member_id := public.my_member_profile_id();
 if member_id is null or p_status not in ('yes','no','maybe') or p_status is null then raise exception 'Invalid availability response'; end if;
 perform pg_advisory_xact_lock(hashtextextended('member-availability:'||member_id,0));
 select * into target from public.fixtures where id=p_fixture;
 if not found or target.cancelled_at is not null or not exists(
  select 1 from public.club_memberships cm where cm.club_id=target.club_id and cm.member_profile_id=member_id and cm.is_active and cm.role::text<>'guest'
 ) then raise exception 'Active club membership is required' using errcode='42501'; end if;
 if not public.my_fixture_availability_stage(p_fixture) then raise exception 'Availability is closed for this fixture. Please refresh and use the selection response if you have been selected.' using errcode='23514'; end if;
 select jsonb_build_object('fixture_id',target.id,'club',c.name,'type',t.name,'venue',v.name,'is_home',target.is_home,'start_at',target.start_at,'end_at',target.end_at) into chosen from public.clubs c left join public.competition_types t on t.id=target.competition_type_id left join public.venues v on v.id=target.venue_id where c.id=target.club_id;
 select coalesce(t.uses_rinks,true), coalesce(target.end_at,target.start_at+make_interval(mins=>coalesce(t.default_duration_minutes,120)))
 into target_uses_rinks,target_end from public.competition_types t where t.id=target.competition_type_id;
 target_end := coalesce(target_end,target.start_at+interval '2 hours');
 if p_status='yes' and coalesce(target_uses_rinks,true) then
  select coalesce(jsonb_agg(jsonb_build_object('fixture_id',f.id,'club',c.name,'type',t.name,'venue',v.name,'is_home',f.is_home,
    'start_at',f.start_at,'end_at',coalesce(f.end_at,f.start_at+make_interval(mins=>coalesce(t.default_duration_minutes,120))),'status',r.status) order by f.start_at,f.id),'[]')
  into peers
  from public.fixtures f join public.clubs c on c.id=f.club_id
  join public.competition_types t on t.id=f.competition_type_id
  left join public.venues v on v.id=f.venue_id
  left join public.fixture_rsvps r on r.fixture_id=f.id and r.member_profile_id=member_id
  where f.id<>p_fixture and public.my_fixture_availability_stage(f.id) and coalesce(t.uses_rinks,true)
    and (f.requires_rsvp or r.id is not null)
    and f.start_at<target_end and coalesce(f.end_at,f.start_at+make_interval(mins=>coalesce(t.default_duration_minutes,120)))>target.start_at
    and exists(select 1 from public.club_memberships cm where cm.club_id=f.club_id and cm.member_profile_id=member_id and cm.is_active and cm.role::text<>'guest')
    and (lower(coalesce(f.section::text,'open')) in ('','open','mixed') or exists(
      select 1 from public.member_profiles mp where mp.id=member_id and
       ((lower(f.section::text) in ('mens','men','male') and lower(mp.sex_at_birth::text) in ('male','m')) or
        (lower(f.section::text) in ('ladies','women','female') and lower(mp.sex_at_birth::text) in ('female','f')))));
  select coalesce(jsonb_agg(x order by x->>'fixture_id'),'[]') into conflicts
    from jsonb_array_elements(peers) x where x->>'status'='yes';
  token := md5(jsonb_build_object('member',member_id,'chosen',chosen,'conflicts',conflicts)::text);
  if jsonb_array_length(conflicts)>0 and token is distinct from p_confirmation then
   return jsonb_build_object('saved',false,'conflicts',conflicts,'chosen',chosen,'confirmation',token);
  end if;
  for peer in select x from jsonb_array_elements(peers) x loop
   insert into public.fixture_rsvps(fixture_id,member_profile_id,status,responded_at)
   values((peer.x->>'fixture_id')::uuid,member_id,'no',now())
   on conflict(fixture_id,member_profile_id) do update set status='no',responded_at=excluded.responded_at where fixture_rsvps.status<>'no';
   changes := changes || jsonb_build_array(jsonb_build_object('fixture_id',peer.x->>'fixture_id','status','no'));
  end loop;
 end if;
 insert into public.fixture_rsvps(fixture_id,member_profile_id,status,responded_at)
 values(p_fixture,member_id,p_status::public.rsvp_status,now())
 on conflict(fixture_id,member_profile_id) do update set status=excluded.status,responded_at=excluded.responded_at;
 return jsonb_build_object('saved',true,'changes',changes||jsonb_build_array(jsonb_build_object('fixture_id',p_fixture,'status',p_status)));
end $function$;
