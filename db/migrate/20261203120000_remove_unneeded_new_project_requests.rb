# frozen_string_literal: true

class RemoveUnneededNewProjectRequests < ActiveRecord::Migration[8.1]
  # Issue 3062. Delete only when the id and the title shown on the dashboard match.
  # Requests 130 (File Browser Testing) and 269 (Fake Project Do Not Approve) stay
  # until RDSS says they are no longer used for testing.
  REQUESTS = {
    352 => "IRB 20352: hackathon on experiment design, with online participant data",
    294 => "IndividualDataArchive",
    297 => "EggImages",
    379 => "Robotics Test Time Scaling",
    385 => "Robotics Test Time Scaling"
  }.freeze

  def up
    REQUESTS.each do |id, title|
      execute <<~SQL.squish
        DELETE FROM new_project_requests
        WHERE id = #{connection.quote(id)}
          AND project_title = #{connection.quote(title)}
      SQL
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
