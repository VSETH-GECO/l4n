module Middleware
  # Answers requests with contradicting IP headers (e.g. a client-supplied
  # `Forwarded` header that disagrees with `X-Forwarded-For`) with a 400.
  #
  # ActionDispatch::RemoteIp computes the client IP lazily and raises
  # IpSpoofAttackError when the headers contradict each other. The first caller
  # is Rails::Rack::Logger, which sits before ActionDispatch::ShowExceptions, so
  # the error escapes to Puma and turns into a 500. Resolving the IP right after
  # RemoteIp lets us reject the request cleanly instead.
  class RejectSpoofedIp
    def initialize(app)
      @app = app
    end

    def call(env)
      begin
        ActionDispatch::Request.new(env).remote_ip
      rescue ActionDispatch::RemoteIp::IpSpoofAttackError => e
        Rails.logger.warn("Rejected request with contradicting IP headers: #{e.message}")
        return [400, { 'content-type' => 'text/plain' }, ['Bad Request']]
      end

      @app.call(env)
    end
  end
end
