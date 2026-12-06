## The program test_cs_m14_r12_protocol_dispatch builds with different entry
## lists: an entry that answers a protocol of its own (`echo`, `x-echo/1`),
## an entry that answers none (`plain`), the tests entry, and a `main:`
## that, under `-d:fixtureMainProtocol`, declares that its own command line
## answers `complete-request/1` (as clispec does for a program's completion
## request). Under `-d:fixtureCompEntry` an entry answers that id too, and
## then takes it from `main`. Each prints which protocol it runs under and
## its arguments.
import entrypoints
import entrypoints/tests

testCase "t1":
  echo "DISPATCHMARKER test"

entryPoint "echo", doc = "answer the protocol x-echo/1",
           protocol = "x-echo/1":
  echo "DISPATCHMARKER echo proto=", entryProtocol(), " args=", entryArgs()

entryPoint "plain", doc = "an entry that answers no protocol":
  echo "DISPATCHMARKER plain proto=", entryProtocol(), " args=", entryArgs()

when defined(fixtureCompEntry):
  entryPoint "comp", doc = "answer completion requests",
             protocol = "complete-request/1":
    echo "DISPATCHMARKER comp proto=", entryProtocol(), " args=", entryArgs()

when defined(fixtureMainProtocol):
  static: addMainProtocol("complete-request/1")

main:
  echo "DISPATCHMARKER main proto=", entryProtocol(), " args=", entryArgs()
