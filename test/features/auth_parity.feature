Feature: Auth error mapping and session contract
  As a member of a tenant community
  I want clear, friendly auth error messages and predictable session states
  So that I never see raw provider errors

  Scenario: Wrong password shows friendly tenant copy
    Given an unsigned visitor
    When they attempt sign-in with a wrong password
    Then they see the friendly wrong-password message
    And they never see a raw provider error
