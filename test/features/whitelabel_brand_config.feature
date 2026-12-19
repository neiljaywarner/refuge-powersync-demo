Feature: White-label brand config and tenant packs

  Scenario: Bema pack hides Belong sensory wording
    Given the Bema tenant pack demo is running
    Then I don't see {'Welcome to Belong'} text
    And I don't see text containing {'fellowship'}
    And I don't see text containing {'autism'}
    And I don't see text containing {'sensory'}
    And I see {'Weekly Study Gathering'} text

  Scenario: Direct messages flag removes the Messages tab
    Given the Bema tenant pack demo is running
    Then I don't see {'Messages'} text

  Scenario: Belong pack hides Bema seed strings
    Given the Belong tenant pack demo is running
    Then I don't see {'Weekly Study Gathering'} text
    And I don't see {'Weekly Discussion'} text
    And I see {'Welcome to Belong'} text