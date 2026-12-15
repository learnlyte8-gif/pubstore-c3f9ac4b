-- Pin privileged function lookup paths and qualify referenced tables.
CREATE OR REPLACE FUNCTION public.increment_download_count(resource_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  UPDATE public.learnlyte_resources
  SET download_count = download_count + 1
  WHERE id = resource_id;
$function$;

CREATE OR REPLACE FUNCTION public.register_push_token(p_token text, p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
begin
  delete from public.expo_push_tokens where token = p_token;
  insert into public.expo_push_tokens (user_id, token, updated_at)
  values (p_user_id, p_token, pg_catalog.now())
  on conflict (token) do update
    set user_id = excluded.user_id, updated_at = pg_catalog.now();
end;
$function$;

-- Public and owner-visible marketplace listings.
DROP POLICY IF EXISTS "Agro public read" ON public.agro_listings;
CREATE POLICY "Agro public read" ON public.agro_listings
FOR SELECT TO anon, authenticated
USING (
  active = true
  OR EXISTS (
    SELECT 1 FROM public.suppliers s
    WHERE s.id = agro_listings.supplier_id
      AND s.owner_id = (select auth.uid())
  )
);

DROP POLICY IF EXISTS "Stays public read" ON public.stays;
CREATE POLICY "Stays public read" ON public.stays
FOR SELECT TO anon, authenticated
USING (
  active = true
  OR EXISTS (
    SELECT 1 FROM public.suppliers s
    WHERE s.id = stays.supplier_id
      AND s.owner_id = (select auth.uid())
  )
);

DROP POLICY IF EXISTS "Certifications public read" ON public.supplier_certifications;
CREATE POLICY "Certifications public read" ON public.supplier_certifications
FOR SELECT TO anon, authenticated
USING (
  verified = true
  OR EXISTS (
    SELECT 1 FROM public.suppliers s
    WHERE s.id = supplier_certifications.supplier_id
      AND s.owner_id = (select auth.uid())
  )
);

DROP POLICY IF EXISTS "Inspection reports are public" ON public.inspection_reports;
CREATE POLICY "Inspection reports are public" ON public.inspection_reports
FOR SELECT TO anon, authenticated
USING (
  verified = true
  OR EXISTS (
    SELECT 1 FROM public.suppliers s
    WHERE s.id = inspection_reports.supplier_id
      AND s.owner_id = (select auth.uid())
  )
);

-- Public supplier storefronts remain available; owners and admins can also read unpublished rows.
DROP POLICY IF EXISTS "Suppliers are public" ON public.suppliers;
CREATE POLICY "Suppliers are public" ON public.suppliers
FOR SELECT TO anon
USING (
  verified = true
  OR onboarding_completed_at IS NOT NULL
  OR mirror_of IS NOT NULL
  OR EXISTS (SELECT 1 FROM public.products p WHERE p.supplier_id = suppliers.id)
);
CREATE POLICY "Suppliers visible to signed-in users" ON public.suppliers
FOR SELECT TO authenticated
USING (
  verified = true
  OR onboarding_completed_at IS NOT NULL
  OR mirror_of IS NOT NULL
  OR owner_id = (select auth.uid())
  OR (select public.has_role((select auth.uid()), 'admin'))
  OR EXISTS (SELECT 1 FROM public.products p WHERE p.supplier_id = suppliers.id)
);

-- Personal profiles, courier details and account roles.
DROP POLICY IF EXISTS "Profiles viewable by authenticated users" ON public.profiles;
CREATE POLICY "Profiles viewable by authenticated users" ON public.profiles
FOR SELECT TO authenticated
USING (
  user_id = (select auth.uid())
  OR profile_completed = true
  OR (select public.has_role((select auth.uid()), 'admin'))
);

DROP POLICY IF EXISTS "Couriers viewable by authenticated users" ON public.courier_profiles;
CREATE POLICY "Couriers viewable by authenticated users" ON public.courier_profiles
FOR SELECT TO authenticated
USING (
  active = true
  OR user_id = (select auth.uid())
  OR (select public.has_role((select auth.uid()), 'admin'))
);

DROP POLICY IF EXISTS "Signed-in users can view roles" ON public.user_roles;
CREATE POLICY "Signed-in users can view roles" ON public.user_roles
FOR SELECT TO authenticated
USING (user_id = (select auth.uid()));

-- Only the public top-up configuration is readable by every signed-in user.
DROP POLICY IF EXISTS "platform_settings read auth" ON public.platform_settings;
CREATE POLICY "platform_settings read auth" ON public.platform_settings
FOR SELECT TO authenticated
USING (key = 'manual_topup');

-- Open sourcing requests stay public; owners retain access to closed requests.
DROP POLICY IF EXISTS "RFQs public read" ON public.rfqs;
CREATE POLICY "RFQs public read" ON public.rfqs
FOR SELECT TO anon, authenticated
USING (status = 'open' OR buyer_id = (select auth.uid()));

-- Social interactions inherit the visibility of their parent post or profile.
DROP POLICY IF EXISTS "Comments public read" ON public.job_post_comments;
CREATE POLICY "Comments public read" ON public.job_post_comments
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.job_posts jp
    WHERE jp.id = job_post_comments.post_id
      AND (jp.visibility = 'public' OR jp.author_id = (select auth.uid()))
  )
);

DROP POLICY IF EXISTS "Likes public read" ON public.job_post_likes;
CREATE POLICY "Likes public read" ON public.job_post_likes
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.job_posts jp
    WHERE jp.id = job_post_likes.post_id
      AND (jp.visibility = 'public' OR jp.author_id = (select auth.uid()))
  )
);

DROP POLICY IF EXISTS "Education public read" ON public.job_seeker_education;
CREATE POLICY "Education public read" ON public.job_seeker_education
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.job_seeker_profiles jsp
    WHERE jsp.user_id = job_seeker_education.user_id
      AND jsp.visibility = 'public'
  )
);

DROP POLICY IF EXISTS "Experiences public read" ON public.job_seeker_experiences;
CREATE POLICY "Experiences public read" ON public.job_seeker_experiences
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.job_seeker_profiles jsp
    WHERE jsp.user_id = job_seeker_experiences.user_id
      AND jsp.visibility = 'public'
  )
);

DROP POLICY IF EXISTS "Endorsements public read" ON public.job_skill_endorsements;
CREATE POLICY "Endorsements public read" ON public.job_skill_endorsements
FOR SELECT TO anon, authenticated
USING (
  endorser_id = (select auth.uid())
  OR endorsee_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.job_seeker_profiles jsp
    WHERE jsp.user_id = job_skill_endorsements.endorsee_id
      AND jsp.visibility = 'public'
  )
);

-- Follow relationships are visible to their participants and on completed public profiles.
DROP POLICY IF EXISTS "user_follows public read" ON public.user_follows;
CREATE POLICY "user_follows public read" ON public.user_follows
FOR SELECT TO authenticated
USING (
  follower_id = (select auth.uid())
  OR followee_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = user_follows.followee_id
      AND p.profile_completed = true
  )
);

-- Live interactions are visible only for streams that have gone live.
DROP POLICY IF EXISTS "Live msgs public read" ON public.live_messages;
CREATE POLICY "Live msgs public read" ON public.live_messages
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.live_streams ls
    WHERE ls.id = live_messages.stream_id
      AND ls.status IN ('live', 'ended')
  )
);

DROP POLICY IF EXISTS "Reactions public read" ON public.live_reactions;
CREATE POLICY "Reactions public read" ON public.live_reactions
FOR SELECT TO anon, authenticated
USING (
  user_id = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.live_streams ls
    WHERE ls.id = live_reactions.stream_id
      AND ls.status IN ('live', 'ended')
  )
);

-- Learning resources must belong to an available subject; uploaders always retain access.
DROP POLICY IF EXISTS "learnlyte_resources_read" ON public.learnlyte_resources;
CREATE POLICY "learnlyte_resources_read" ON public.learnlyte_resources
FOR SELECT TO authenticated
USING (
  uploaded_by = (select auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.learnlyte_subjects ls
    WHERE ls.id = learnlyte_resources.subject_id
  )
);

-- Ratings for completed rides are public without exposing the underlying ride details.
CREATE OR REPLACE FUNCTION public.ride_rating_is_public(_ride_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.rides r
    WHERE r.id = _ride_id AND r.status = 'completed'
  );
$function$;
REVOKE EXECUTE ON FUNCTION public.ride_rating_is_public(uuid) FROM public;
GRANT EXECUTE ON FUNCTION public.ride_rating_is_public(uuid) TO anon, authenticated, service_role;

DROP POLICY IF EXISTS "Public read ratings" ON public.ride_ratings;
CREATE POLICY "Public read ratings" ON public.ride_ratings
FOR SELECT TO anon, authenticated
USING (
  rater_id = (select auth.uid())
  OR ratee_id = (select auth.uid())
  OR public.ride_rating_is_public(ride_id)
);

-- Learning uploads and deletions are limited to each file's owner.
DROP POLICY IF EXISTS "learnlyte_storage_write" ON storage.objects;
CREATE POLICY "learnlyte_storage_write" ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'learnlyte-resources'
  AND owner = (select auth.uid())
);

DROP POLICY IF EXISTS "learnlyte_storage_delete" ON storage.objects;
CREATE POLICY "learnlyte_storage_delete" ON storage.objects
FOR DELETE TO authenticated
USING (
  bucket_id = 'learnlyte-resources'
  AND owner = (select auth.uid())
);

-- Chat media is readable by its uploader or a member of the conversation in its path.
DROP POLICY IF EXISTS "chat-media auth read" ON storage.objects;
CREATE POLICY "chat-media auth read" ON storage.objects
FOR SELECT TO authenticated
USING (
  bucket_id = 'chat-media'
  AND (
    owner = (select auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.conversation_members cm
      WHERE cm.user_id = (select auth.uid())
        AND cm.conversation_id::text = (storage.foldername(name))[2]
    )
  )
);
