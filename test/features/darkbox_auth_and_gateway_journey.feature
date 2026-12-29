# Issue #234 — Dark-box full-stack auth, feed, and messaging journey

Feature: RefugePowerSyncDemoApp dark-box sign-in and community journey
  Scenario: Invalid sign-in shows friendly copy and keeps community locked
    Given RefugePowerSyncDemoApp is opened signed out
    When the member submits an invalid password
    Then the sign-in wall remains and friendly error copy appears

  Scenario: Valid sign-in unlocks feed, reflection publishing, and direct messages
    Given RefugePowerSyncDemoApp is opened signed out
    When the member signs in with valid credentials
    Then the sign-in wall disappears
    And the member can publish a reflection and open direct messages
