cmake_minimum_required(VERSION 3.16)
project(sekisho_fixture C)

add_library(greeter greeter.c)
add_executable(greeter_test greeter_test.c)
target_link_libraries(greeter_test PRIVATE greeter)

enable_testing()
add_test(NAME greeter_test COMMAND greeter_test)
