Feature: refuge_ui demo modules

  Scenario: Courses only hides the community
    Given the courses only demo is running
    Then I see {'Courses'} text
    And I don't see {'Community'} text
    And I don't see {'Messages'} text

  Scenario: Community only shows messages
    Given the community only demo is running
    Then I see {'Community'} text
    And I see {'Messages'} text
    And I don't see {'Courses'} text

  Scenario: Community without messages hides messages
    Given the community without messages demo is running
    Then I see {'Community'} text
    And I don't see {'Messages'} text
    And I don't see {'Send a message'} text
