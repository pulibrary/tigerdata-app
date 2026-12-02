# frozen_string_literal: true

class FileInventoryJob < ApplicationJob
  # Create the FileInventoryRequest as soon as the job is created, not when it is performed
  before_enqueue do |job|
    project = Project.find(job.arguments.first[:project_id])
    project_metadata = ProjectMetadata.new(project)
    FileInventoryRequest.create(user_id: job.arguments.first[:user_id], project_id: job.arguments.first[:project_id], job_id: @job_id, state: InventoryRequest::PENDING,
                                request_details: { project_title: project_metadata.title })
  end

  # This is required because the before_enqueue does not get called when perform_now is run on a job
  # We include both before_perform and before_enqueue so perform_now and perform_later will work as desired
  before_perform do |job|
    project = Project.find(job.arguments.first[:project_id])
    inventory_request = FileInventoryRequest.find_by(user_id: job.arguments.first[:user_id], project_id: job.arguments.first[:project_id], job_id: @job_id)
    project_metadata = ProjectMetadata.new(project)
    if inventory_request.blank?
      FileInventoryRequest.create(user_id: job.arguments.first[:user_id], project_id: job.arguments.first[:project_id], job_id: @job_id, state: InventoryRequest::PENDING,
                                  request_details: { project_title: project_metadata.title })
    end
  end

  def perform(user_id:, project_id:, mediaflux_session:)
    project = Project.find(project_id)
    raise "Invalid project id #{project_id} for job #{job_id}" if project.nil?
    user = User.find(user_id)
    raise "Invalid user id #{user_id} for job #{job_id}" if user.nil?
    Rails.logger.debug inspect

    if system_or_missing_session?(mediaflux_session)
      fail_inventory_request(user_id: user.id, project: project, job_id: @job_id, error: "Mediaflux user session required")
      return
    end

    # set the mediaflux session to the one the user created, do not just utilize the system one
    user.mediaflux_from_session({ mediaflux_session: })

    # Queries Mediaflux for the file list and saves it to a CSV file.
    filename = filename_for_export
    Rails.logger.info "Exporting file list to #{filename} for project #{project_id} (session: #{mediaflux_session})"
    file_inventory = ProjectFileInventory.new(project: project, session_id: mediaflux_session, filename:)
    file_inventory.generate
    Rails.logger.info "Export file generated #{filename} for project #{project_id} (session: #{mediaflux_session})"

    # Update the job record as completed
    update_inventory_request(user_id: user.id, project: project, job_id: @job_id, filename: filename)
  rescue Mediaflux::SessionExpired => e
    # do not retry we can not continue if the session is expired
    fail_inventory_request(user_id: user.id, project: project, job_id: @job_id)
  end

  private

  def system_or_missing_session?(session_id)
    session_id.blank? || session_id == SystemUser.mediaflux_session
  end

  def filename_for_export
    raise "Shared location is not configured" if Rails.configuration.mediaflux["shared_files_location"].blank?
    pathname = Pathname.new(Rails.configuration.mediaflux["shared_files_location"])
    pathname.join("#{job_id}.csv").to_s
  end

  def fail_inventory_request(user_id:, project:, job_id:, error: "Mediaflux session expired")
    inventory_request = FileInventoryRequest.find_by(user_id: user_id, project_id: project.id, job_id: job_id)
    project_metadata = ProjectMetadata.new(project)
    request_details = { project_title: project_metadata.title, error: error }
    inventory_request.update(state: InventoryRequest::FAILED, request_details: request_details,
                             completion_time: Time.current.in_time_zone("America/New_York"))
    inventory_request
  rescue ActiveRecord::StatementInvalid
    Rails.logger.info "Export - failing inventory request details for project #{project.id} job_id: #{job_id} failed, about to retry"
    ActiveRecord::Base.connection_pool.release_connection
    retry
  end

  def update_inventory_request(user_id:, project:, job_id:, filename:)
    Rails.logger.info "Export - updating inventory request details for project #{project.id}"
    inventory_request = FileInventoryRequest.find_by(user_id: user_id, project_id: project.id, job_id: job_id)
    project_metadata = ProjectMetadata.new(project)
    request_details = { output_file: filename, project_title: project_metadata.title, file_size: File.size(filename) }
    inventory_request.update(state: InventoryRequest::COMPLETED, request_details: request_details,
                             completion_time: Time.current.in_time_zone("America/New_York"))
    Rails.logger.info "Export - updated inventory request details for project #{project.id}"
    inventory_request
  rescue ActiveRecord::StatementInvalid
    Rails.logger.info "Export - updating inventory request details for project #{project.id} failed, about to retry"
    ActiveRecord::Base.connection_pool.release_connection
    retry
  end
end
