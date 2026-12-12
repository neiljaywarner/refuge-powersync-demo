Feature: Parity foundation semantics and tenant packs

  Scenario: Published semantics ids match the frozen v1 baseline
    Then the published semantics contract matches the baseline

  Scenario: Belong signed-in fixture exposes the feed tab id
    Given the belong signed in demo is running
    Then the semantics id {'feed_tab'} is exposed
    And I see {"Feed"} text

  Scenario: Published contract rejects a removed semantics id
    When a semantics id is removed from the published contract
    Then the contract regression test fails

  Scenario: Bema tenant title comes from the template pack
    Given the bema tenant demo is running
    Then I see {"Bema Study Group"} text
    And I don't see {"Belong"} text