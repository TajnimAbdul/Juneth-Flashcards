#!/bin/zsh
# Runs the tests, from a copy of the project outside the Documents folder. Options for xcodebuild can follow, such as
# -only-testing:JunethFlashcardTests/StudySessionTests.
#
# When a test fails, Apple's test tools look for its source file from inside the app. If that's in Documents, macOS asks
# whether the app may see the folder, and the tests wait for an answer. Allowing it lasts only until the next build, as
# the app is signed without a developer account.
set -euo pipefail
cd "${0:A:h}/.."

project=$PWD
derived=~/Library/Developer/Xcode/DerivedData/JunethFlashcard-isolated
source=$derived/Source

mkdir -p "$source"
rsync -a --delete --exclude /build --exclude /.git --exclude /stitch_craft_pixel_flashcards "$project/" "$source/"

# An app ID of its own gives it another library than the learner's. What it prints names the files in the project, not
# in the copy.
cd "$source"
xcodebuild -project JunethFlashcard.xcodeproj -scheme JunethFlashcard -derivedDataPath "$derived" \
    APP_ID_SUFFIX=.mcptest test "$@" 2>&1 | sed -l "s|$source|$project|g"
