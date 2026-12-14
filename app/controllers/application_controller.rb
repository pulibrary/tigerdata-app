# frozen_string_literal: true

class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception
  before_action :authenticate_user!
  before_action :mediaflux_session
  around_action :mediaflux_session_errors
  around_action :mediaflux_login_errors
  before_action :emulate_user
  before_action :downtime_check

  helper_method :breadcrumbs

  def new_session_path(_scope)
    new_user_session_path
  end

  def after_sign_in_path_for(_resource)
    mediaflux_passthru_path
    # "/users/#{@user.id}"
  end

  def require_admin_user
    head :forbidden unless current_user&.eligible_sysadmin?
  end

  def breadcrumbs
    @breadcrumbs ||= []
  end

  def add_breadcrumb(name, path = nil)
    breadcrumbs << Breadcrumb.new(name, path)
  end

  # Render a 404 page for any undefined route
  def render_not_found
    render file: Rails.public_path.join("404.html").to_s, layout: false, status: :not_found
  end

  private

  def mediaflux_session
    logger.debug "Application Session #{session[:mediaflux_session]} cas: #{session[:active_web_user]}"
    unless ["passthru", "cas"].include?(action_name)
      current_user&.mediaflux_from_session(session)
    end
  end

  def mediaflux_session_errors
    yield
  rescue ActionView::Template::Error, Mediaflux::SessionExpired => e
    raise unless e.is_a?(Mediaflux::SessionExpired) || e.cause.is_a?(Mediaflux::SessionExpired)
    if session[:active_web_user] || file_listing_action?
      redirect_for_login(path: request.path)
    elsif session_error_handler
      retry
    else
      raise
    end
  end

  def redirect_for_login(path:)
    if Flipflop.entra_enabled?
      req = Mediaflux::ClientLogonRequest.new
      if req.error?
        flash[:alert] = "Failed to refresh your mediaflux session. #{req.response_error}"
        redirect_to destroy_user_session_path # make the user login again if we can't refresh the session
      else
        session["application_user"] = current_user.uid
        redirect_to req.redirect_url, allow_other_host: true
      end
    else
      redirect_to mediaflux_passthru_path(path: path)
    end
  end

  def mediaflux_login_errors
    yield
  rescue Mediaflux::SessionError
    if session_error_handler
      retry
    else
      raise
    end
  end

  # File listings must not be retried on the system account. That account can see files the user cannot.
  def file_listing_action?
    controller_path == "projects" && %w[directory_listing list_contents].include?(action_name)
  end

  def session_error_handler
    @retry_count ||= 0
    @retry_count += 1

    current_user.clear_mediaflux_session(session)
    current_user.mediaflux_from_session(session)
    @retry_count < 3 # If the session is expired we should not have to retry more than once, but let's have a little wiggle room
  end

  def emulate_user
    return if Rails.env.production?
    return if current_user.blank? || !current_user.trainer

    if session[:emulation_role]
      if session[:emulation_role] == "Eligible Data Sponsor"
        emulate_sponsor
      elsif session[:emulation_role] == "Eligible Data Manager"
        emulate_manager
      elsif session[:emulation_role] == "System Administrator"
        emulate_sysadmin
      elsif session[:emulation_role] == "Eligible Data User"
        emulate_data_user
      elsif session[:emulation_role] == "Return to Self"
        return_to_self
      end
    end
  end

  def emulate_sponsor
    current_user.eligible_sponsor = true
    current_user.eligible_manager = false
    current_user.sysadmin = false
  end

  def emulate_manager
    current_user.eligible_manager = true
    current_user.eligible_sponsor = false
    current_user.sysadmin = false
  end

  def emulate_sysadmin
    current_user.sysadmin = true
    current_user.eligible_manager = false
    current_user.eligible_sponsor = false
  end

  def emulate_data_user
    current_user.eligible_sponsor = false
    current_user.eligible_manager = false
    current_user.sysadmin = false
    current_user.trainer = false
  end

  def return_to_self
    current_user.eligible_sponsor = false
    current_user.eligible_manager = false
    current_user.sysadmin = false
  end

  def downtime_check(with_redirect: true)
    if Flipflop.disable_login? || Flipflop.planned_maintenance?
      if current_user&.eligible_sysadmin?
        flash[:notice] = I18n.t(:only_sysadmin_users)
      else
        redirect_to root_path if with_redirect
        flash[:notice] = I18n.t(:no_login_currently)
      end
    end
  end
end
