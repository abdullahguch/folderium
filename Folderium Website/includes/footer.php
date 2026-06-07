		<footer class="bg-gray-900 text-white py-12">
			<div class="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
				<div class="grid grid-cols-1 md:grid-cols-4 gap-8">
					<div>
						<div class="flex items-center mb-4">
							<img src="folderium-logo.svg" alt="Folderium Logo" class="w-8 h-8 mr-3" />
							<span class="text-xl font-bold">Folderium</span>
						</div>
						<p class="text-gray-400">
							A modern file manager for macOS, built with Swift and SwiftUI.
						</p>
					</div>

					<div>
						<h3 class="text-lg font-semibold mb-4">Product</h3>
						<ul class="space-y-2 text-gray-400">
							<li><a href="index.php#features" class="hover:text-white transition-colors">Features</a></li>
							<li><a href="index.php#download" class="hover:text-white transition-colors">Download</a></li>
						</ul>
					</div>

					<div>
						<h3 class="text-lg font-semibold mb-4">Community</h3>
						<ul class="space-y-2 text-gray-400">
							<li><a href="https://github.com/abdullahguch/folderium" class="hover:text-white transition-colors">GitHub</a></li>
							<li><a href="https://github.com/abdullahguch/folderium/issues" class="hover:text-white transition-colors">Issues</a></li>
						</ul>
					</div>

					<div>
						<h3 class="text-lg font-semibold mb-4">Legal</h3>
						<ul class="space-y-2 text-gray-400">
							<li><a href="privacy-policy.php" class="hover:text-white transition-colors">Privacy Policy</a></li>
							<li><a href="https://github.com/abdullahguch/folderium/blob/main/LICENSE" class="hover:text-white transition-colors">License</a></li>
							<li><a href="https://github.com/abdullahguch/folderium/blob/main/CONTRIBUTING.md" class="hover:text-white transition-colors">Contributing</a></li>
						</ul>
					</div>
				</div>

				<div class="border-t border-gray-800 mt-8 pt-8 text-center text-gray-400">
					<p>&copy; 2024 Folderium. All rights reserved.</p>
				</div>
			</div>
		</footer>

		<script>
			document.addEventListener("DOMContentLoaded", function () {
				const mobileMenuButton = document.getElementById("mobile-menu-button");
				const mobileMenu = document.getElementById("mobile-menu");
				const mobileMenuOverlay = document.getElementById("mobile-menu-overlay");
				const mobileMenuClose = document.getElementById("mobile-menu-close");

				function openMobileMenu() {
					mobileMenu.classList.remove("translate-x-full");
					mobileMenuOverlay.classList.remove("hidden");
					document.body.style.overflow = "hidden";
				}

				function closeMobileMenu() {
					mobileMenu.classList.add("translate-x-full");
					mobileMenuOverlay.classList.add("hidden");
					document.body.style.overflow = "";
				}

				if (mobileMenuButton && mobileMenu && mobileMenuOverlay) {
					mobileMenuButton.addEventListener("click", openMobileMenu);
					if (mobileMenuClose) mobileMenuClose.addEventListener("click", closeMobileMenu);
					mobileMenuOverlay.addEventListener("click", closeMobileMenu);
					mobileMenu.querySelectorAll("a").forEach((link) => {
						link.addEventListener("click", closeMobileMenu);
					});
					document.addEventListener("keydown", function (e) {
						if (e.key === "Escape" && !mobileMenu.classList.contains("translate-x-full")) {
							closeMobileMenu();
						}
					});
				}
			});

			window.addEventListener("scroll", function () {
				const nav = document.querySelector("nav");
				if (window.scrollY > 100) {
					nav.classList.add("bg-opacity-95", "backdrop-blur-sm");
				} else {
					nav.classList.remove("bg-opacity-95", "backdrop-blur-sm");
				}
			});
		</script>
	</body>
</html>
