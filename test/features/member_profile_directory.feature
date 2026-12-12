Feature: Member profile and directory (Phase 1)

  Scenario: Saving a new display name updates the directory
    Given the community only demo is running
    And the Search tab is selected
    When Maya opens her profile sheet
    And Maya sets display name to "Maya Field"
    And Maya saves her profile
    Then I see {"Maya Field"} text

  Scenario: A member who opts out is hidden from other browsers
    Given the community only demo is running
    And Jordan opts out of the member directory
    When Alex opens the Search tab
    Then I don't see {"Jordan"} text

  Scenario: Another member's row opens their profile dialog
    Given the community only demo is running
    And the Search tab is selected
    When Alex taps Maya in the member directory
    Then I see {"Listed in the member directory."} text