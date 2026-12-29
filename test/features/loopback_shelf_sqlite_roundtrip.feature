# Issue #237 — Loopback HTTP + real SQLite PowerSyncDatabase dark-box round-trip

Feature: Loopback HTTP gateway and SQLite PowerSyncDatabase round-trip
  Scenario: Authenticated reflection write persists in SQLite and uploads over loopback HTTP
    Given RefugePowerSyncDemoApp is backed by a real SQLite PowerSyncDatabase and loopback HTTP server
    When the member submits a reflection in the composer
    Then the reflection renders from SQLite watch streams
    And connector uploadData sends POST /api/auth/token and POST /batch with the Bearer JWT
    And ps_crud drains cleanly

  Scenario: Read-only demo HTTP 403 rejection clears ps_crud and records a dead letter
    Given the loopback /batch endpoint returns HTTP 403 demo_read_only
    When the member submits a reflection and connector uploadData runs
    Then ps_crud drains cleanly
    And LivePowerSyncStore records a 403 dead letter for sanctuary_reflections
