<?php
$pageTitle = 'Privacy Policy - Folderium';
$pageDescription = 'Folderium privacy policy. The macOS app does not collect personal data. All file operations stay on your Mac.';
include 'includes/header.php';
?>

<main class="pt-24 pb-20 bg-folderium-light-gray min-h-screen">
	<div class="max-w-3xl mx-auto px-4 sm:px-6 lg:px-8">
		<div class="bg-white rounded-2xl shadow-lg p-8 md:p-12">
			<h1 class="text-3xl md:text-4xl font-bold text-gray-900 mb-3">Privacy Policy</h1>
			<p class="text-gray-500 mb-10">Last updated: June 7, 2026</p>

			<div class="prose prose-gray max-w-none space-y-8 text-gray-700 leading-relaxed">
				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">Overview</h2>
					<p>
						Folderium is a native macOS file manager. We designed it to work locally on your Mac without
						accounts, cloud sync, or in-app analytics. This policy explains what Folderium does and does
						not do with your information.
					</p>
				</section>

				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">The Folderium App</h2>

					<h3 class="text-lg font-semibold text-gray-900 mt-4 mb-2">Data we do not collect</h3>
					<p>Folderium does <strong>not</strong> collect, transmit, or sell:</p>
					<ul class="list-disc pl-6 space-y-2 mt-2">
						<li>Personal information (name, email, phone number)</li>
						<li>File names, file contents, or folder paths</li>
						<li>Usage analytics or crash reports sent to us</li>
						<li>Location data, contacts, photos metadata, or other device data</li>
					</ul>

					<h3 class="text-lg font-semibold text-gray-900 mt-6 mb-2">How the app works</h3>
					<ul class="list-disc pl-6 space-y-2">
						<li>
							<strong>Local file operations.</strong> Copy, move, rename, delete, search, and archive
							actions are performed on your Mac. Folderium does not upload your files to our servers.
						</li>
						<li>
							<strong>App Sandbox.</strong> Folderium runs in the macOS App Sandbox. It can access folders
							you explicitly grant through the system open panel, plus standard user folders covered by
							app entitlements (such as Downloads, Pictures, Music, and Movies).
						</li>
						<li>
							<strong>Remembered folders.</strong> When you grant access to a folder, Folderium may store a
							security-scoped bookmark on your Mac so it can reopen that folder after you restart the app.
							These bookmarks stay on your device and are not sent to us.
						</li>
						<li>
							<strong>Settings and preferences.</strong> View options, sort order, pinned locations, and
							similar preferences are stored locally on your Mac.
						</li>
						<li>
							<strong>No network access.</strong> Folderium does not require network connectivity for core
							features and does not include built-in telemetry.
						</li>
					</ul>

					<h3 class="text-lg font-semibold text-gray-900 mt-6 mb-2">Third-party integrations</h3>
					<ul class="list-disc pl-6 space-y-2">
						<li>
							<strong>macOS system services.</strong> Features such as QuickLook thumbnails, Spotlight
							search, and opening Terminal use Apple system APIs on your device.
						</li>
						<li>
							<strong>Archive tools.</strong> Some archive formats may use command-line tools already
							present on your Mac (for example <code class="text-sm bg-gray-100 px-1 rounded">unzip</code>
							or <code class="text-sm bg-gray-100 px-1 rounded">tar</code>). These tools run locally.
						</li>
						<li>
							<strong>Mac App Store purchases.</strong> If you buy Folderium on the Mac App Store, payment
							and purchase records are handled by Apple under
							<a href="https://www.apple.com/legal/privacy/" class="text-folderium-blue hover:underline" target="_blank" rel="noopener noreferrer">Apple's Privacy Policy</a>.
						</li>
					</ul>
				</section>

				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">This Website</h2>
					<p>
						Our marketing website may use third-party analytics (such as Google Analytics) to understand
						aggregate visitor traffic. That data is processed by the analytics provider according to their
						policies. The website does not receive your Folderium app file data.
					</p>
					<p class="mt-3">
						You can control cookies and tracking through your browser settings and any consent tools offered
						by the analytics provider.
					</p>
				</section>

				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">Children's Privacy</h2>
					<p>
						Folderium is not directed at children under 13, and we do not knowingly collect personal
						information from children.
					</p>
				</section>

				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">Changes to This Policy</h2>
					<p>
						We may update this policy from time to time. When we do, we will revise the "Last updated" date
						at the top of this page. Continued use of Folderium after changes means you accept the updated
						policy.
					</p>
				</section>

				<section>
					<h2 class="text-xl font-bold text-gray-900 mb-3">Contact</h2>
					<p>
						Questions about this privacy policy can be sent by opening an issue on
						<a href="https://github.com/abdullahguch/folderium/issues" class="text-folderium-blue hover:underline" target="_blank" rel="noopener noreferrer">GitHub</a>.
					</p>
				</section>
			</div>
		</div>
	</div>
</main>

<?php include 'includes/footer.php'; ?>
