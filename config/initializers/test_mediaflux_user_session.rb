# frozen_string_literal: true

# System specs sign in through Devise and never complete the Mediaflux CAS passthru.
# The suite still has to open project folders. Mark an existing test Mediaflux session
# as a user session before the controller runs. Production does not load this file.
if Rails.env.test?
  class TestMediafluxUserSession
    def initialize(app)
      @app = app
    end

    def call(env)
      session = env["rack.session"]
      if session.respond_to?(:[]=) && session[:mediaflux_session].present?
        session[:active_web_user] = true
      end
      @app.call(env)
    end
  end

  Rails.application.config.middleware.insert_after ActionDispatch::Session::CookieStore, TestMediafluxUserSession
end
