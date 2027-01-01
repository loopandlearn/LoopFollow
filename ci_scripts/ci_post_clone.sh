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

# --- Automatic updates -----------------------------------------------------------------------------------------------
# With the workflow environment variable AUTO_UPDATE = true, every build that runs first brings in what is new in the
# upstream repository's branch of the same name, so nobody has to sync their fork. The upstream is the UPSTREAM_REPO the
# GitHub build syncs from (loopandlearn/LoopFollow, or LoopFollow_Second or _Third in those copies). This changes only
# the copy being built, never the fork. If the update can't be added, the build stops rather than build the fork's
# older code.
auto_update=$(echo "$AUTO_UPDATE" | tr "[:upper:]" "[:lower:]")
if { [ "$auto_update" = true ] || [ "$auto_update" = 1 ]; } && [ -z "$AUTO_UPDATED" ]; then
    upstream=$(sed -n 's/^ *UPSTREAM_REPO: *\([^ #]*\).*/\1/p' .github/workflows/build_LoopFollow.yml | head -n 1)
    if [ -z "$upstream" ]; then
        echo "error: Automatic updates are on, but UPSTREAM_REPO is missing from .github/workflows/build_LoopFollow.yml."
        exit 1
    fi
    if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
        git fetch --unshallow origin
    fi
    if ! git fetch "https://github.com/$upstream.git" "refs/heads/$CI_BRANCH"; then
        echo "error: Automatic updates are on, but $upstream's branch '$CI_BRANCH' could not be downloaded. Try again later. If it keeps failing, check that the branch is main or dev."
        exit 1
    fi
    if ! git -c user.name="Xcode Cloud" -c user.email=xcode-cloud@localhost merge --no-edit FETCH_HEAD; then
        echo "error: Automatic updates are on, but your fork's own changes conflict with $upstream's $CI_BRANCH branch. Sync your fork on GitHub and fix the conflicts, or turn automatic updates off."
        exit 1
    fi
    echo "Xcode Cloud: building with the latest $upstream $CI_BRANCH: $(git rev-parse --short FETCH_HEAD)"
    # The update may have changed this script, so continue with the new one.
    export AUTO_UPDATED=1
    exec sh ci_scripts/ci_post_clone.sh
fi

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
