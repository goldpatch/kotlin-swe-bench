#!/bin/bash
set -e

cd /home/thunderbird-android
git config core.autocrlf input
git config core.filemode false
echo ".gitattributes" >> .git/info/exclude
git add .
git reset --hard
bash /home/check_git_changes.sh
git checkout efec27f58acb8159ce85ac40045c13e3a9232739
bash /home/check_git_changes.sh
bash /home/seal_git_history.sh /home/thunderbird-android

# Enable the Gradle build cache so the compile output warmed here is reused by the run scripts
mkdir -p "$GRADLE_USER_HOME"
grep -qxF 'org.gradle.caching=true' "$GRADLE_USER_HOME/gradle.properties" 2>/dev/null || \
  echo 'org.gradle.caching=true' >> "$GRADLE_USER_HOME/gradle.properties"

# The repository enables Gradle's incubating isolated-projects mode (gradle.properties), which rejects the
# cross-project task lookup in harbor-gradle.init.gradle. The user-home property overrides the project one
# for every Gradle invocation in the image (image build, agent, verifier); the project files stay untouched.
grep -qxF 'org.gradle.unsafe.isolated-projects=false' "$GRADLE_USER_HOME/gradle.properties" 2>/dev/null || \
  echo 'org.gradle.unsafe.isolated-projects=false' >> "$GRADLE_USER_HOME/gradle.properties"

# The base commit depends on net.thunderbird.components.core:outcome:0.1.0-SNAPSHOT from the Sonatype snapshot
# repository, which no longer serves that snapshot (HTTP 404 since at least 2026-12-14). The 0.1.0 release of the
# same artifact has been on Maven Central since 2026-10-12. This user-home init script resolves the expired snapshot
# to the release for every Gradle invocation in the image; the project files stay untouched, and a release module
# never needs the network again once cached, which the no-network agent runs require.
mkdir -p "$GRADLE_USER_HOME/init.d"
cat > "$GRADLE_USER_HOME/init.d/tb-components-snapshot.gradle" <<'INIT'
allprojects {
    configurations.configureEach {
        resolutionStrategy.dependencySubstitution {
            substitute(module("net.thunderbird.components.core:outcome:0.1.0-SNAPSHOT"))
                .using(module("net.thunderbird.components.core:outcome:0.1.0"))
                .because("the 0.1.0-SNAPSHOT expired from central.sonatype.com; 0.1.0 is the release of the same artifact")
        }
    }
}
INIT

# Fix: ensure minSdk is at least 26 to be compatible with mozilla.components library requirements
find . \( -name "*.kt" -o -name "*.gradle" -o -name "*.gradle.kts" \) |   xargs grep -l "minSdk\|sdkMin" 2>/dev/null |   xargs sed -i -E 's/(minSdk([Vv]ersion)?\s*[=]?\s*)[0-9]+/\126/g;s/(sdkMin\s*=\s*)[0-9]+/\126/g' 2>/dev/null || true

./gradlew -I /home/harbor-gradle.init.gradle harborCompileDebugUnitTests \
  --configuration-cache --max-workers=${MAX_WORKERS:-2} --continue --build-cache
./gradlew -I /home/harbor-gradle.init.gradle harborDebugUnitTests \
  --dry-run --configuration-cache --max-workers=${MAX_WORKERS:-2} --continue --build-cache

find . -type d \( \
  -path '*/build/outputs/apk' -o \
  -path '*/build/reports' -o \
  -path '*/build/test-results' \
\) -prune -exec rm -rf -- {} +

# Prune redundant Gradle artifacts (keep the dependency cache and build cache needed for offline runs)
rm -rf "$GRADLE_USER_HOME"/wrapper/dists/*/*.zip "$GRADLE_USER_HOME"/daemon "$GRADLE_USER_HOME"/native 2>/dev/null || true
