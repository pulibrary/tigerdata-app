# frozen_string_literal: true

class ProjectsController < ApplicationController
  before_action :set_breadcrumbs
  before_action :authenticate_user!

  def details
    return if project_metadata.blank?
    refresh_storage_details
    add_breadcrumb(@presenter.title, project_path)
    add_breadcrumb("Details")

    storage_capacity = project_metadata.storage_capacity
    size = storage_capacity[:size]
    unit = storage_capacity[:unit]

    @requested_size = size[:requested]
    @requested_unit = unit[:requested]

    @approved_size = size[:approved]
    @approved_unit = unit[:approved]

    @project_session = "details"
    @show_quota_breakdown = params["quota"] == "true"

    respond_to do |format|
      format.html do
        render
      end
      format.json do
        render json: project.to_json
      end
      format.xml do
        render xml: @presenter.to_xml
      end
    end
  end

  def index
    if current_user.eligible_sysadmin?
      search_projects
    else
      flash[:alert] = I18n.t(:access_denied)
      redirect_to dashboard_path
    end
  end

  # GET "projects/:id"
  def show
    return if project_metadata.blank?
    refresh_storage_details

    add_breadcrumb(@presenter.title, project_path)
    add_breadcrumb("Contents")

    @project_session = "content"
    respond_to do |format|
      format.html { render }
      format.xml {
        render xml: @presenter.to_xml
      }
    end
  end

  # GET "projects/:id/directory-listing"
  # Used via an AJAX call to retrieve the list of files for a given path within a project
  def directory_listing
    return if project_metadata.blank?
    return unless user_mediaflux_session?

    path_id = params["pathid"]&.to_i || project.mediaflux_id
    # TODO: We should not be adding the '+1' below to make the test pass.  Complete from mediaflux or another way to calculate it should really be correct
    mediaflux_data = project.directory_listing(session_id: current_user.mediaflux_session, collection_id: path_id, size: Rails.configuration.project_file_display_limit)
    if mediaflux_data[:error]
      render json: { error: mediaflux_data[:error] }
    else
      data = {
        fileListUrl: project_file_explorer_url,
        currentPathId: path_id,
        files: mediaflux_data[:files].map { |file| ProjectFileShowPresenter.new(file) },
        complete: mediaflux_data[:complete]
      }
      render json: data
    end
  end

  # GET "projects/:id/:id-mf"
  #
  # This action is used to render the mediaflux metadata for a project.
  def show_mediaflux
    project_id = params[:id]
    project = Project.find(project_id)
    respond_to do |format|
      format.xml do
        render xml: project.mediaflux_meta_xml(user: current_user)
      end
    end
  rescue => ex
    Rails.logger.error "Error getting MediaFlux XML for project #{project_id}, user #{current_user.uid}: #{ex.message}"
    render json: { error: "Error fetching Mediaflux XML for this project" }
  end

  def list_contents
    return if project_metadata.blank?
    return unless user_mediaflux_session?

    project_job_service.list_contents_job(user: current_user)

    json_response = {
      message: "File list for \"#{project_metadata.title}\" is being generated in the background. A link to the downloadable file list will be available in the \"Recent Activity\" section of your dashboard when it is available. You may safely navigate away from this page or close this tab."
    }
    render json: json_response
  rescue => ex
    message = "Error producing document list (project id: #{project&.id}): #{ex.message}"
    Rails.logger.error(message)
    Honeybadger.notify(message)
    render json: { message: "Document list could not be generated." }
  end

  def file_list_download
    job_id = params[:job_id]
    file_inventory_request = FileInventoryRequest.where(job_id: job_id).first
    if file_inventory_request.nil?
      # TODO: handle error
      redirect_to "/"
    elsif file_inventory_request.user_id != current_user.id
      flash[:alert] = I18n.t(:access_denied)
      redirect_to dashboard_path
    else
      filename = file_inventory_request.output_file
      params[:id] = file_inventory_request.project_id
      if project_metadata
        current_time = Time.current.in_time_zone("America/New_York").strftime("%Y-%m-%d-%H-%M")
        file_out = "filelist-#{project_metadata.doi_path}-#{current_time}.csv"
        send_data File.read(filename), type: "text/plain", filename: file_out, disposition: "attachment"
      end
    end
  end

  def send_globus_access_request
    project_id = params[:project_id].to_i
    TigerdataMailer.with(project_id: project_id, submitter: current_user).globus_access_request.deliver_later
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def send_storage_increase_request
    project_id = params[:project_id].to_i
    requested_capacity = params[:requested_capacity]
    justification = params[:justification]
    growth_expectation = params[:growth_expectation]
    date_needed = params[:date_needed]
    @project = Project.find(project_id)

    # use the one that was stored on the show page load unless there isn't one
    quota_breakdown = @project.metadata_json[:quota_breakdown]
    if quota_breakdown.blank?
      @project_metadata = ProjectMetadata.new(@project)
      quota_breakdown = refresh_storage_details
      raise "Error! no quota information can be gathered from medialfux. #{flash[:notice]}" if quota_breakdown.blank?

    end

    TigerdataMailer.with(
      project_id: project_id,
      submitter: current_user,
      requested_capacity: requested_capacity,
      justification: justification,
      growth_expectation: growth_expectation,
      date_needed: date_needed,
      quota_breakdown: quota_breakdown
    ).storage_increase_request.deliver_later
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def refresh_storage_details
    result = ProjectQuotaRefresh.new.call(current_user:, project_metadata:)
    if result.failure?
      old_breakdown = project_metadata.quota_breakdown
      last_updated = old_breakdown.fetch("updated_from_mediaflux_on", project_metadata.created_on)
      flash[:notice] = "Error refreshing storage data.  Showing data from #{last_updated}. Error: #{result.failure}"
      old_breakdown
    else
      result.value!
    end
  end

  def project_job_service
    @project_job_service ||= ProjectJobService.new(project:)
  end

  # asset.query must run as the signed-in Mediaflux user. The system account can see every file.
  def user_mediaflux_session?
    return true if session[:active_web_user] && current_user.mediaflux_session.present?

    passthru = mediaflux_passthru_path(path: request.fullpath)
    if request.format.json?
      render json: { redirect: passthru }, status: :unauthorized
    else
      redirect_to passthru
    end
    false
  end

  def project
    @project ||= begin
      project = Project.find(params[:id])
      if project.nil? || project.mediaflux_id.blank?
        flash[:alert] = I18n.t(:access_denied)
        redirect_to dashboard_path
        nil
      else
        project
      end
    end
  end

  def project_metadata
    return nil if project.blank?
    @project_metadata ||= begin
      project_metadata = ProjectMetadata.new(project)
      project_metadata.update_with_mediaflux_data(session_id: current_user.mediaflux_session)

      @presenter = ProjectShowPresenter.new(project_metadata, current_user)
      if @presenter.user_has_access?(user: current_user)
        project_metadata
      else
        flash[:alert] = I18n.t(:access_denied)
        redirect_to dashboard_path
        nil
      end
    end
  end

  def set_breadcrumbs
    add_breadcrumb("Dashboard", dashboard_path)
  end

  def search_projects
    @title_query = if params[:title_query].present?
                     params[:title_query]
    else
      "*" # default to all projects
                   end
    result = ProjectSearch.new.call(search_string: @title_query, requestor: current_user)
    if result.success?
      flash[:notice] = "Successful search in Mediaflux for #{@title_query}"
      @project_presenters = result.value!
    else
      flash[:notice] = "Error searching projects for #{@title_query}.  Error: #{result.failure}"
      @project_presenters = []
    end
  end
end
