Feature: Notifications and moderation safe returns
  Fast in-memory coverage for the notifications panel, saved reflections,
  and moderation cancel paths. No live network.

  Scenario: Notifications panel lists unread and read notices
    Given the belong signed in demo is running
    When I open the Notifications tab
    Then I see {'Notifications (2 unread)'} text
    And I see {'New reply on your reflection'} text
    And I see {'Direct message from Jordan'} text
    And I see {'Weekly study guide ready'} text

  Scenario: Empty notifications panel shows the caught-up state
    Given the empty notifications demo is running
    When I open the Notifications tab
    Then I see {'No notifications yet'} text
    And I see {'You are all caught up.'} text

  Scenario: Tapping a notice marks it read and follows the deep link
    Given the belong signed in demo is running
    When I open the Notifications tab
    And I tap {'Direct message from Jordan'} text
    Then I see {'Checking in before Sunday gathering.'} text
    When I open the Notifications tab
    Then I see {'Notifications (1 unread)'} text

  Scenario: Mark all read clears the unread heading
    Given the belong signed in demo is running
    When I open the Notifications tab
    And I tap {'Mark all read'} text
    Then I see {'Notifications'} text
    And I don't see {'Notifications (2 unread)'} text
    And I don't see {'Mark all read'} text

  Scenario: Saving a reflection toggles the saved state
    Given the community feed demo is running
    And a reflection {'Keep this for later'} is visible
    When I tap {'Save'} text
    Then I see {'Saved'} text
    When I tap {'Saved'} text
    Then I see {'Save'} text

  Scenario: Delete-account cancel returns without requesting deletion
    Given the community feed demo is running
    When I tap {'Delete my account'} text
    Then I see {'Keep my account'} text
    When I tap {'Keep my account'} text
    Then I don't see {'Keep my account'} text
    And I see {'Delete my account'} text
    And I don't see {'Deletion requested. Nothing has been erased yet. A later step will finish this with you.'} text

  Scenario: Paused account delete cancel stays paused and undeleted
    Given the community feed demo is running
    When I tap {'Pause account'} text
    And I tap {'Delete my account'} text
    Then I see {'Keep my account'} text
    When I tap {'Keep my account'} text
    Then I see {'Your account is paused. People will not see you in the directory until you resume.'} text
    And I see {'Resume'} text
    And I see {'Delete my account'} text
    And I don't see {'Deletion requested. Nothing has been erased yet. A later step will finish this with you.'} text

  Scenario: Report sheet cancel returns without saving a report
    Given the community feed demo is running
    And I select persona {'Alex'}
    And I type {'Needs a look'} in the composer
    And I tap send on the composer
    And I select persona {'Maya'}
    When I tap {'Report'} text
    Then I see {'Tell us what is wrong'} text
    When I dismiss the report sheet
    Then I don't see {'Tell us what is wrong'} text
    And I don't see {'Report saved. A person will look at this.'} text
    And I see {'Needs a look'} text
