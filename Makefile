.PHONY: test app run clean receiver receiver-test home home-test

test:
	cd EmberCore && swift test

app:
	xcodegen --quiet
	xcodebuild -project Ember.xcodeproj -scheme Ember -configuration Debug -destination "platform=macOS,arch=arm64" -derivedDataPath DerivedData build -quiet

run: app
	open DerivedData/Build/Products/Debug/Ember.app

clean:
	rm -rf DerivedData Ember.xcodeproj EmberCore/.build

GRADLE = cd receiver && JAVA_HOME=/opt/homebrew/opt/openjdk@21 ./gradlew -q

receiver:
	$(GRADLE) assembleDebug
	mkdir -p Ember/Resources
	cp receiver/app/build/outputs/apk/debug/app-debug.apk Ember/Resources/EmberReceiver.apk

receiver-test:
	$(GRADLE) testDebugUnitTest

HOME_GRADLE = cd home && JAVA_HOME=/opt/homebrew/opt/openjdk@21 ./gradlew -q

home:
	$(HOME_GRADLE) assembleDebug
	mkdir -p Ember/Resources
	cp home/app/build/outputs/apk/debug/app-debug.apk Ember/Resources/EmberHome.apk

home-test:
	$(HOME_GRADLE) testDebugUnitTest

