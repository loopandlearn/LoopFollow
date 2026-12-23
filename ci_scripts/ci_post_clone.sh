#!/bin/sh
# Xcode Cloud runs this right after it clones the repository (ci_scripts/ci_post_clone.sh).
# It does what the GitHub build's own steps do for LoopFollow: decides whether an automatic build is due, and gives the
# build the team ID.
set -e

# --- Automatic builds: at most one a month --------------------------------------------------------------------------
# A build you start yourself (CI_START_CONDITION manual or manual_rebuild) always runs.
# Xcode Cloud has no monthly schedule, so set the workflow's "On a Schedule for a Branch" start condition to weekly.
# Runs 7 days apart land in days 8 to 14 of a month exactly once, so only that run builds. Days are counted in UTC, the
# same for every run, so the time zone of the schedule doesn't matter.
# Builds started by a push or a pull request never run: syncing the fork must not use up build hours by itself.
# A script can't cancel a build, only fail it, so a run that isn't due stops here as failed, within about a minute
# and before anything is compiled. Set the workflow's notification to successful builds only to keep the inbox quiet.
case "${CI_START_CONDITION:-manual}" in
    manual | manual_rebuild)
        echo "Xcode Cloud: started by hand, building"
        ;;
    schedule)
        day=$(date -u +%d | sed 's/^0//')
        if [ "$day" -lt 8 ] || [ "$day" -gt 14 ]; then
            echo "error: not building. The monthly automatic build runs on the scheduled day that falls on the 8th to 14th (UTC); today is the $day. Start a build by hand to build now."
            exit 1
        fi
        echo "Xcode Cloud: monthly automatic build (day $day), building"
        ;;
    *)
        echo "error: not building. Automatic builds for '$CI_START_CONDITION' are off; only the monthly schedule and builds started by hand run. Remove this start condition from the workflow."
        exit 1
        ;;
esac

cd "$CI_PRIMARY_REPOSITORY_PATH"

# --- Team ID ---------------------------------------------------------------------------------------------------------
# The GitHub build hands the team ID to Fastlane as the TEAMID secret. Xcode Cloud knows the team the workflow belongs
# to (CI_TEAM_ID), so nothing has to be set up or committed. Config.xcconfig includes LoopFollowConfigOverride.xcconfig,
# which git ignores. A fork that committed its own override keeps it.
if [ -z "$CI_TEAM_ID" ]; then
    echo "error: Xcode Cloud did not provide CI_TEAM_ID"
    exit 1
fi
if grep -q '^ *LF_DEVELOPMENT_TEAM *=' LoopFollowConfigOverride.xcconfig 2>/dev/null; then
    echo "Xcode Cloud: LoopFollowConfigOverride.xcconfig already sets the team ID, left as it is"
else
    echo "LF_DEVELOPMENT_TEAM = $CI_TEAM_ID" >> LoopFollowConfigOverride.xcconfig
    echo "Xcode Cloud: team ID written to LoopFollowConfigOverride.xcconfig"
fi

# --- Branch ----------------------------------------------------------------------------------------------------------
# The app reads its branch from git (Scripts/capture-build-details.sh). Xcode Cloud may check out the commit without
# its branch, which the app would show as detached. Put the branch back.
if [ -n "$CI_BRANCH" ]; then
    git checkout -B "$CI_BRANCH"
    echo "Xcode Cloud: on branch $CI_BRANCH"
fi
