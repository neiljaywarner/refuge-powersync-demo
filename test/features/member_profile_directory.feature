Feature: Member profile and directory (Phase 1)

  Scenario: Saving a new display name updates the directory
    Given the community only demo is running
    And the Search tab is selected
    When Maya opens her profile sheet
    And Maya sets display name to {"Maya Field"}
    And Maya saves her profile
    And Maya closes her profile sheet
    Then Maya's directory row shows {"Maya Field"}

  Scenario: Directory opt-out hides a member and survives reload
    Given the community only demo is running
    And Jordan opts out of the member directory
    When the community only demo is reloaded
    And Alex opens the Search tab
    Then Jordan is not in the member directory

  Scenario: Another member's row opens their profile dialog
    Given the community only demo is running
    When Alex opens the Search tab
    And Alex taps Maya in the member directory
    Then I see {"Listed in the member directory."} text