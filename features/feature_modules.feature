Feature: Feature modules

  Scenario: Courses only
    Given courses are enabled
    And community is disabled
    Then the rail shows Courses
    And the rail does not show Community or Messages
    And no community table is synced

  Scenario: Community only
    Given community is enabled
    And courses are disabled
    Then the rail shows Community and Messages
    And the rail does not show Courses

  Scenario: Community without direct messages
    Given community is enabled
    And direct messages are disabled
    Then the rail shows Community
    And the rail does not show Messages
    And direct messages are not synced
