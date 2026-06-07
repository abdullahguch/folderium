<?php
$pageTitle = $pageTitle ?? 'Folderium - Modern File Manager for macOS';
$pageDescription = $pageDescription ?? 'A native macOS dual-pane file manager built with Swift and SwiftUI.';
?>
<!DOCTYPE html>
<html lang="en">
	<head>
		<meta charset="UTF-8" />
		<meta name="viewport" content="width=device-width, initial-scale=1.0" />
		<title><?php echo htmlspecialchars($pageTitle, ENT_QUOTES, 'UTF-8'); ?></title>
		<meta name="description" content="<?php echo htmlspecialchars($pageDescription, ENT_QUOTES, 'UTF-8'); ?>" />
		<link rel="icon" type="image/svg+xml" href="folderium-logo.svg" />
		<link rel="alternate icon" href="folderium-logo.svg" />
		<script src="https://cdn.tailwindcss.com"></script>
		<script>
			tailwind.config = {
				theme: {
					extend: {
						colors: {
							"folderium-blue": "#007AFF",
							"folderium-gray": "#1C1C1E",
							"folderium-light-gray": "#F2F2F7",
						},
					},
				},
			};
		</script>
		<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css" />
	</head>
	<body class="bg-white text-gray-900">
		<nav class="bg-white shadow-lg fixed w-full top-0 z-50">
			<div class="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
				<div class="flex justify-between items-center h-16">
					<div class="flex items-center">
						<a href="index.php" class="flex-shrink-0 flex items-center">
							<img src="folderium-logo.svg" alt="Folderium Logo" class="w-8 h-8 mr-3" />
							<span class="text-xl font-bold text-gray-900">Folderium</span>
						</a>
					</div>
					<div class="hidden md:block">
						<div class="ml-10 flex items-baseline space-x-4">
							<a href="index.php#features" class="text-gray-600 hover:text-folderium-blue px-3 py-2 rounded-md text-sm font-medium transition-colors">Features</a>
							<a href="index.php#download" class="text-gray-600 hover:text-folderium-blue px-3 py-2 rounded-md text-sm font-medium transition-colors">Download</a>
							<a href="privacy-policy.php" class="text-gray-600 hover:text-folderium-blue px-3 py-2 rounded-md text-sm font-medium transition-colors">Privacy</a>
							<a href="index.php#github" class="text-gray-600 hover:text-folderium-blue px-3 py-2 rounded-md text-sm font-medium transition-colors">GitHub</a>
						</div>
					</div>
					<div class="md:hidden">
						<button id="mobile-menu-button" class="text-gray-600 hover:text-folderium-blue focus:outline-none focus:text-folderium-blue" aria-label="Open menu">
							<i class="fas fa-bars text-xl"></i>
						</button>
					</div>
				</div>
			</div>
		</nav>

		<div id="mobile-menu-overlay" class="md:hidden fixed inset-0 bg-black bg-opacity-50 z-40 hidden"></div>

		<div id="mobile-menu" class="md:hidden fixed top-0 right-0 h-full w-80 bg-white shadow-2xl z-50 transform translate-x-full transition-transform duration-300 ease-in-out">
			<div class="flex flex-col h-full">
				<div class="flex items-center justify-between p-6 border-b border-gray-200">
					<a href="index.php" class="flex items-center">
						<img src="folderium-logo.svg" alt="Folderium Logo" class="w-8 h-8 mr-3" />
						<span class="text-xl font-bold text-gray-900">Folderium</span>
					</a>
					<button id="mobile-menu-close" class="text-gray-600 hover:text-folderium-blue focus:outline-none" aria-label="Close menu">
						<i class="fas fa-times text-xl"></i>
					</button>
				</div>
				<div class="flex-1 px-6 py-6 space-y-2">
					<a href="index.php#features" class="text-gray-600 hover:text-folderium-blue block px-4 py-4 rounded-lg text-lg font-medium transition-colors hover:bg-gray-50">Features</a>
					<a href="index.php#download" class="text-gray-600 hover:text-folderium-blue block px-4 py-4 rounded-lg text-lg font-medium transition-colors hover:bg-gray-50">Download</a>
					<a href="privacy-policy.php" class="text-gray-600 hover:text-folderium-blue block px-4 py-4 rounded-lg text-lg font-medium transition-colors hover:bg-gray-50">Privacy</a>
					<a href="https://github.com/abdullahguch/folderium" class="text-gray-600 hover:text-folderium-blue block px-4 py-4 rounded-lg text-lg font-medium transition-colors hover:bg-gray-50">GitHub</a>
				</div>
			</div>
		</div>
