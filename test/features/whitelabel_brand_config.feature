Feature: White-label brand config and tenant packs

  Scenario: Bema pack hides Belong sensory wording
    Given the Bema tenant pack demo is running
    Then I don't see {'Harbor Circle'} text
    And I don't see {'fellowship'} text
    And I don't see {'autism'} text
    And I don't see {'sensory'} text
    And I see {'Weekly Study Gathering'} text

  Scenario: Direct messages flag removes the Messages tab
    Given the Bema tenant pack demo is running
    Then I don't see {'Messages'} text

  Scenario: Belong pack hides Bema seed strings
    Given the Belong tenant pack demo is running
    Then I don't see {'Weekly Study Gathering'} text
    And I don't see {'Weekly Discussion'} text
    And I see {'Harbor Circle'} text