# frozen_string_literal: true

class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  def cas
    access_token = request.env["omniauth.auth"]
    @user = User.from_cas(access_token)

    set_cas_session

    if @user.nil? && access_token&.provider == "cas"
      Rails.logger.warn "User from CAS with netid #{access_token&.uid} was not found. Provider: cas"
      redirect_to help_path
      flash.notice = "You can not be signed in at this time."
    elsif @user.nil?
      Rails.logger.warn "User from CAS with netid #{access_token&.uid} was not found. Provider: #{access_token&.provider}"
      redirect_to root_path
      flash.alert = "You are not a recognized CAS user."
    else
      sign_in_and_redirect @user, event: :authentication # this will throw if @user is not activated
    end
  end

  def entra_id
    access_token = request.env["omniauth.auth"]
    @user = User.from_entra_id(access_token)
    session[:cas_login_url] = nil
    session[:cas_validation_url] = nil

    if @user.nil? && access_token&.provider == "cas"
      Rails.logger.warn "User from CAS with netid #{access_token&.uid} was not found. Provider: cas"
      redirect_to help_path
      flash.notice = "You can not be signed in at this time."
    elsif @user.nil?
      Rails.logger.warn "User from CAS with netid #{access_token&.uid} was not found. Provider: #{access_token&.provider}"
      redirect_to root_path
      flash.alert = "You are not a recognized CAS user."
    else
      # current_user.mediaflux_login(token, session, token_type: "oauth")
      req = Mediaflux::ApplicationLogonRequest.new
      req.resolve
      session[:entra_redirect_url] = req.redirect_url
      scope    = Devise::Mapping.find_scope!(@user)
      sign_in(scope, @user, event: :authentication)
      redirect_to req.redirect_url, allow_other_host: true
    end
  end

  private

  def set_cas_session
    strategy = request.env["omniauth.strategy"]
    if strategy.present?
      service_url = strategy.append_params(mediaflux_extra_url, { url: request.referer })
      session[:cas_login_url] = strategy.login_url(service_url)
      session[:cas_validation_url] = strategy.service_validate_url(service_url, "")
    end
  end
end
