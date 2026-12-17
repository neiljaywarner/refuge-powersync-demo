Feature: Feed authoring and engagement

  Background:
    Given the community feed demo is running

  Scenario: Send shows a spinner and ignores a second tap
    When I type {'Hello feed'} in the composer
    And I tap send on the composer
    Then the composer send button shows a spinner
    When I tap send on the composer again
    Then only one {'Hello feed'} post appears

  Scenario: Care reaction toggles off
    Given a reflection {'Encourage'} is visible
    When I tap care on {'Encourage'}
    Then care count for {'Encourage'} is {1}
    When I tap care on {'Encourage'}
    Then care count for {'Encourage'} is {0}

  Scenario: Every sort option reorders without crashing
    Given reflections {'Alpha'} and {'Beta'} are visible
    When I pick sort {'Newest'}
    Then the feed does not crash
    When I pick sort {'Oldest'}
    Then the feed does not crash
    When I pick sort {'Most care'}
    Then the feed does not crash
    When I pick sort {'Saved first'}
    Then the feed does not crash

  Scenario: Delete own post removes it from the feed
    Given I posted {'Remove me'}
    When I delete my post {'Remove me'}
    Then I don't see {'Remove me'} text

  Scenario: Pending reply survives closing the thread sheet
    Given a reflection {'Thread host'} is visible
    When I open the thread for {'Thread host'}
    And I type {'Pending reply'} in the thread composer
    And I tap send on the thread composer
    And I close the thread sheet before send completes
    Then the pending reply stays queued