Feature: Belong V2 daily journeys
  Implemented member journeys run against in-memory DemoSession fixtures and
  FakeSanctuarySyncStore. No live network. Pending M2 specs live in the next
  feature and stay skipped.

  Scenario: Signed-in home exposes the feed and Belong navigation
    Given the belong signed in demo is running
    Then the semantics id {'feed_tab'} is exposed
    And the semantics id {'belong_bottom_nav'} is exposed
    And I see {'Feed'} text
    And I see {'Home'} text
    And I see {'Notifications'} text
    And I see {'Search'} text

  Scenario: Member posts a reflection on the home feed
    Given the community feed demo is running
    When I type {'A quiet morning note'} in the composer
    And I tap send on the composer
    Then only one {'A quiet morning note'} post appears

  Scenario: Care reaction can be added to a reflection
    Given the community feed demo is running
    And a reflection {'Hold this gently'} is visible
    When I tap care on {'Hold this gently'}
    Then care count for {'Hold this gently'} is {1}

  Scenario: Reply stays queued when the thread sheet closes
    Given the community feed demo is running
    And a reflection {'Thread host'} is visible
    When I open the thread for {'Thread host'}
    And I type {'I hear you'} in the thread composer
    And I tap send on the thread composer
    And I close the thread sheet before send completes
    Then the pending reply stays queued

  Scenario: Member can delete their own post
    Given the community feed demo is running
    And I posted {'Remove me from the feed'}
    When I delete my post {'Remove me from the feed'}
    Then I don't see {'Remove me from the feed'} text

  Scenario: Search tab opens another member profile
    Given the community only demo is running
    When Alex opens the Search tab
    And Alex taps Maya in the member directory
    Then I see {'Listed in the member directory.'} text

  Scenario: Messages stay hidden when the module is off
    Given the community without messages demo is running
    Then I see {'Community'} text
    And I don't see {'Messages'} text
    And I don't see {'Send a message'} text

  Scenario: Mocked PowerSync store surfaces a live reflection
    Given the powersync wired demo is running
    Then I see {'Syncing...'} text
    And I see {'Live synced reflection'} text

  Scenario: Belong tenant pack keeps Belong copy
    Given the Belong tenant pack demo is running
    Then I see {'Welcome to Belong'} text
    And I don't see {'Weekly Study Gathering'} text

Feature: Belong V2 merged member journeys
  Fast Drift-mocked coverage for features already on main: profile editing,
  About, moderation pause and the scrollable report sheet, direct-message
  scrolling, and space-filtered reflection authoring.

  Scenario: Profile editing sheet exposes display name and save
    Given the belong signed in demo is running
    When Maya opens her profile sheet
    Then I see {'Display name'} text
    And I see {'Save profile'} text
    And I see {'Listed in member directory'} text

  Scenario: About dialog shows the tenant name and build stamp
    Given the about dialog is shown
    Then I see {'Belong'} text
    And I see {'Build 0.1.0'} text
    And I see {'Close'} text

  Scenario: Pausing an account shows the paused banner
    Given the community feed demo is running
    When I tap {'Pause account'} text
    Then I see {'Your account is paused. People will not see you in the directory until you resume.'} text
    And I see {'Resume'} text

  Scenario: Delete-account confirm can be cancelled
    Given the community feed demo is running
    When I tap {'Delete my account'} text
    Then I see {'Keep my account'} text
    When I tap {'Keep my account'} text
    Then I don't see {'Keep my account'} text
    And I see {'Delete my account'} text

  Scenario: Report sheet stays reachable and submits a calm reason
    Given the community feed demo is running
    When I select persona {'Alex'}
    And I type {'Needs a look'} in the composer
    And I tap send on the composer
    And I select persona {'Maya'}
    And I tap {'Report'} text
    Then I see {'Tell us what is wrong'} text
    When I tap {'This feels harmful'} text
    And I tap {'Send report'} text
    Then I see {'Report saved. A person will look at this.'} text

  Scenario: Direct messages list scrolls to the last matching row
    Given the scrollable direct messages list is shown
    Then I see {'Note 1'} text
    When I scroll until I see {'Note 20'} text
    Then I see {'Note 20'} text

  Scenario: Messages tab shows the seeded Jordan thread
    Given the belong signed in demo is running
    When Maya opens the Messages tab
    Then I see {'Checking in before Sunday gathering.'} text

  Scenario: Spaces directory lists sanctuary spaces in sort order
    Given the belong signed in demo is running
    Then I see {'Reading table'} text
    And I see {'Prayer'} text
    And I see {'Study'} text

  Scenario: Space-filtered composer keeps a new reflection visible
    Given the community feed demo is running
    When Maya selects the Prayer space
    And I type {'A prayer for the filtered feed'} in the composer
    And I tap send on the composer
    Then only one {'A prayer for the filtered feed'} post appears

Feature: Pending Belong V2 M2 specs
  Skipped executable specs for open issues. Flutter testWidgets skip is
  boolean, so each scenario title carries the GitHub issue number.
  Pending #83: Messages tab still lists device notes, not sender-and-time rows.
  Pending #101: avatar crop and photo upload are not implemented.
  Pending #107: delete undo window is not implemented.

  @scenarioParams: skip: true
  Scenario: [#83] Messages tab lists direct_messages with sender name and body
    Given the community only demo is running
    Then I see {'Maya sent a message'} text

  @scenarioParams: skip: true
  Scenario: [#101] Saving a cropped avatar updates the profile once
    Given the community only demo is running
    Then I see {'Change photo'} text

  @scenarioParams: skip: true
  Scenario: [#107] Undo restores a deleted post within the undo window
    Given the community feed demo is running
    And I posted {'Bring this back'}
    When I delete my post {'Bring this back'}
    Then I see {'Undo'} text
