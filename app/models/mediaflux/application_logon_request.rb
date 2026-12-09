# frozen_string_literal: true

module Mediaflux
  class ApplicationLogonRequest < Request
    # Specifies the logon service within the Mediaflux API
    # @return [String]
    def self.service
      "authentication.provider.client.logon"
    end

    # @return [String] the URL to redirect the user to for authentication with Mediaflux
    def redirect_url
      @redirect_url ||= response_redirect_url
    end

    private

    class << self
      # The Rails configuration options specifying the Mediaflux server
      # @return [Hash]
      def mediaflux
        Rails.configuration.mediaflux
      end
    end

    def response_redirect_element
      response_xml.xpath("response/reply/result/redirect-url").text
    end

    def response_redirect_url
      value = response_redirect_element
      value.strip
    end

    def build_http_request_body(name:)
      # <args><provider>princeton-entra</provider><success-uri>/dams/?__login.popup=1</success-uri><failure-uri>/dams/?__login.popup=1</failure-uri></args>
      super do |xml|
        xml.args do
          xml.provider "princeton-entra"
          xml.send(:'success-uri') do
            xml.text(Rails.application.routes.url_helpers.mediaflux_entra_url)
          end
          xml.send(:'failure-uri') do
            xml.text(Rails.application.routes.url_helpers.mediaflux_entra_url)
          end
        end
      end
    end
  end
end
