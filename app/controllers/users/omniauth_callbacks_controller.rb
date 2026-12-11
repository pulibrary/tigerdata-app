# frozen_string_literal: true

class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  def cas
    access_token = request.env["omniauth.auth"]
    @user = User.from_cas(access_token)

    set_cas_session

    if @user.nil? && access_token&.provider == "cas"
      # without "&"
      # if access token is not nil and not access_token.provider == cas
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
    entra_operation = HandleEntraCallback.new
    result = entra_operation.call(access_token:)
    if result.success?
      result_hash = result.value!
      @user = result_hash["user"]
      session[:application_user] = @user.uid
      redirect_to result_hash["url"], allow_other_host: true
    else
      Rails.logger.error("Error handling entra callback, error: #{result.failure}")
      redirect_to help_path
      flash.notice = "You can not be signed in at this time."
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
