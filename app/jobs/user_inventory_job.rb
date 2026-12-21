# frozen_string_literal: true

class UserInventoryJob < ApplicationJob
  # Step 1: Get all Inactive NETIDs
  def list_inactive_accounts
    # call princeton_users to get all inactive accounts
    inactive_accounts = PrincetonUsers.list_all_users_from_ldap
    Rails.logger.debug { "Inactive accounts: #{inactive_accounts}" }
  end

  # Step 2: Get all projects that have inactive accounts associated with them
  def list_affected_projects; end

  # Step 3: Generate report containing affected projects
  def perform
    list_inactive_accounts
  end
end
