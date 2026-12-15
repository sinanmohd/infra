; extends

; NOTE: upstream covers a string testScript in runTest and nixosTest,

; (runNixOSTest) testScript
(apply_expression
  function: (_) @_func
  argument: (_
    (_)*
    (_
      (binding
        attrpath: (attrpath) @_func_name
        expression: (_
          (string_fragment) @injection.content
          (#set! injection.language "python")))
      (#eq? @_func_name "testScript")
      (#lua-match? @_func "^.*%.*runNixOSTest$")
      (#set! injection.combined))))

; (runTest, nixosTest, runNixOSTest) testScript as a function
(apply_expression
  function: (_) @_func
  argument: (_
    (_)*
    (_
      (binding
        attrpath: (attrpath) @_func_name
        expression: (function_expression
          body: [
            (_
              (string_fragment) @injection.content)
            (let_expression
              body: (_
                (string_fragment) @injection.content))
          ]
          (#set! injection.language "python")))
      (#eq? @_func_name "testScript")
      (#match? @_func "\\v(runTest|nixosTest|runNixOSTest)$")
      (#set! injection.combined))))
