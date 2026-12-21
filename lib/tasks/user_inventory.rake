# frozen_string_literal: true

namespace :user_inventory do
  # Call user inventory job
  desc "Runs a file inventory job (asks for the MediaFlux credentials to use)"
  task run: :environment do
    UserInventoryJob.perform_now
  end

end