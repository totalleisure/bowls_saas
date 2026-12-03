/// Member-bookable Pre-Select fixtures share the player/opponent workflow
/// whether the competition is internal or external to the club.
bool isExternalMemberFixtureType(Map<String, dynamic>? type) =>
    type?['is_internal'] == false &&
    type?['bookable_by_members'] == true &&
    type?['uses_rinks'] != false &&
    type?['selection_mode'] == 'preselect';

bool usesMemberFixtureWorkflow(Map<String, dynamic>? type, String mode) =>
    mode == 'preselect' &&
    (type?['is_internal'] == true || type?['bookable_by_members'] == true);
