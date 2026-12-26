# frozen_string_literal: true

require "minitest/autorun"
require "greeter"

class GreeterTest < Minitest::Test
  def test_greets_by_name
    assert_equal "hello, sekisho", Greeter.greet("sekisho")
  end
end
