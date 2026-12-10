# frozen_string_literal: true

class Users::MediafluxCallbacksController < ApplicationController
  def passthru
    session[:original_path] = params["path"]
    redirect_to session[:cas_login_url], allow_other_host: true
  end

  def cas
    ticket = params[:ticket]
    uri = URI.parse(session[:cas_validation_url])
    token = "#{uri.query}#{ticket}"
    current_user.mediaflux_login(token, session)
    redirect_to(session["original_path"] || dashboard_path)
  end

  def entra
    token = params["__login.token"]
    current_user.mediaflux_login(token, session, token_type: "oauth")
    # TODO: we should do the onmiauth sign_in here after the session is complete
    redirect_to(session["original_path"] || dashboard_path)
  rescue StandardError => e
    if e.message.start_with?("Invalid Logon")
      Rails.logger.error("Mediaflux login failed for user #{current_user.uid}: #{e.message}")
      redirect_to root_path, alert: "Mediaflux login failed. Please try again."
    else
      raise e
    end
  end
end
