require 'test_helper'

# Requests with contradicting IP headers must get a 400, not a 500.
# See lib/middleware/reject_spoofed_ip.rb.
class RejectSpoofedIpTest < ActionDispatch::IntegrationTest
  def test_contradicting_forwarded_headers_are_rejected
    get '/', headers: {
      'Forwarded'       => 'for=127.0.0.1;host=localhost;proto=https',
      'X-Forwarded-For' => 'localhost,45.198.224.153'
    }

    assert_response :bad_request
  end

  def test_consistent_forwarded_headers_pass
    get '/', headers: { 'X-Forwarded-For' => '45.198.224.153' }

    assert_response :success
  end
end
