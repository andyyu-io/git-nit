let () =
  Alcotest.run "git-nit"
    (Review_tests.suites
    @ [
        ("concurrently", Concurrently_tests.tests);
        ("strings", String_tests.tests);
        ("functions", Fun_tests.tests);
        ("paths and files", Path_tests.tests);
        ("error messages", Error_tests.tests);
        ("event filter", Event_filter_tests.tests);
        ("test limit", Limit_tests.tests);
        ("authors", Author_tests.tests);
        ("cli", Cli_tests.tests);
        ("output", Output_tests.tests);
        ("server", Server_tests.tests);
        ("keys", Keys_tests.tests);
        ("themes", Themes_tests.tests);
        ("index command", Index_command_tests.tests);
        ("index setup", Index_setup_tests.tests);
        ("code index", Code_index_tests.tests);
        ("reading order", Reading_order_tests.tests);
        ("auto index", Auto_index_tests.tests);
        ("diffs", Diff_tests.tests);
        ("commits and branches", Repository_tests.tests);
        ("pull requests", Pull_request_tests.tests);
        ("git objects", Git_object_tests.tests);
        ("migrator", Migrator_tests.tests);
        ("patchset migration", Patchset_migration_tests.tests);
        ("query plans", Plan_tests.tests);
        ("line map", Line_map_tests.tests);
        ("language server index", Lsp_index_tests.tests);
        ("lsp2scip", Lsp2scip_tests.tests);
        ("cmt2scip", Cmt2scip_tests.tests);
        ("logs", Logs_tests.tests);
      ])
