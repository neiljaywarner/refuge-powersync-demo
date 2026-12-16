Feature: PowerSync connector and reactive store wiring

  Scenario: Wired PowerSync store surfaces syncing state and live reflections
    Given the powersync wired demo is running
    Then I see {'Syncing...'} text
    And I see {'Live synced reflection'} text

  Scenario: Permanent upload rejection dead letters and appears in Sync inspector
    Given a permanent upload rejection occurs
    Then I see {'Rejected (403) PUT sanctuary_reflections (r-bad)'} text
    And I see {'Live · Synced'} text
