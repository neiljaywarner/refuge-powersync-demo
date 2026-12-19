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

  Scenario: Belong tenant pack keeps Harbor Circle copy
    Given the Belong tenant pack demo is running
    Then I see {'Harbor Circle'} text
    And I don't see {'Weekly Study Gathering'} text

Feature: Pending Belong V2 M2 specs
  Skipped executable specs for open issues. Flutter testWidgets skip is
  boolean, so each scenario title carries the GitHub issue number.
  Pending #82: spaces directory is not implemented.
  Pending #83: direct message rows with sender and time are not listed.
  Pending #101: avatar crop and photo upload are not implemented.
  Pending #103: Vote and Feedback plus About are not implemented.
  Pending #107: delete undo window is not implemented.

  @scenarioParams: skip: true
  Scenario: [#82] Spaces directory lists sanctuary_spaces titles in sort order
    Given the belong signed in demo is running
    Then I see {'Welcome Porch'} text

  @scenarioParams: skip: true
  Scenario: [#83] Messages tab lists direct_messages with sender name and body
    Given the community only demo is running
    Then I see {'Maya sent a message'} text

  @scenarioParams: skip: true
  Scenario: [#101] Saving a cropped avatar updates the profile once
    Given the community only demo is running
    Then I see {'Change photo'} text

  @scenarioParams: skip: true
  Scenario: [#103] About dialog shows the tenant name and build stamp
    Given the belong signed in demo is running
    Then I see {'Vote & Feedback'} text

  @scenarioParams: skip: true
  Scenario: [#107] Undo restores a deleted post within the undo window
    Given the community feed demo is running
    And I posted {'Bring this back'}
    When I delete my post {'Bring this back'}
    Then I see {'Undo'} text
