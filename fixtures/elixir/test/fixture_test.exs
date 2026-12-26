defmodule FixtureTest do
  use ExUnit.Case

  test "greets by name" do
    assert Fixture.greet("sekisho") == "hello, sekisho"
  end
end
