# Agent notes

Live Luanti tests are expensive. While developing, run only a few relevant scenarios:

    .harness/run_suite.sh pathfinding quick
    .harness/run_suite.sh pathfinding wall door_closed

Run the full pathfinding suite once at the end:

    .harness/run_suite.sh pathfinding

Run the stock baseline only when you need a comparison with unmodified Mobs Redo:

    .harness/run_suite.sh baseline
