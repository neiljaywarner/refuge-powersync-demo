Feature: PowerSync roundtrip

  Scenario: A reflection reaches a second persona and a private message stays hidden
    Given Maya writes a reflection
    And the same id is written again
    Then Postgres still has one row
    And Alex can see that reflection through PowerSync
    And Alex cannot see a direct message between Maya and Jordan
