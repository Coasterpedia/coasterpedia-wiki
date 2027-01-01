-- New on the site in 2026, oldest first, for Module:SiteYear. Hand-written.
--
-- Picked from planning/2026-whats-new.md (the full list) and Alex's "Wiki
-- Updates - Q1 2026" Discord post, keeping what a reader or editor would
-- notice. Coasterpedia Tools (February) is left out: the upload wizard
-- replaced it in July and it no longer runs.
--
-- shot names the card's screenshots, File:Coasterpedia 2026 <shot> light.png
-- and ... dark.png (scripts/site-year-shots.mjs makes them).
return {
	{ month = 'March', name = 'Choose your units', shot = 'units',
		text = 'Switch every measurement on the site between metric and imperial from the preferences panel.',
		target = 'Nemesis', link = 'Try it on an article' },
	{ month = 'March', name = 'Filter the ride type guide', shot = 'ride-types',
		text = 'The guide to ride types can be filtered by what a ride does.',
		target = 'Coasterpedia:Guide to ride types', link = 'Open the guide' },
	{ month = 'April', name = 'The attractions browser', shot = 'browser',
		text = 'Filter and search attractions and parks by their stats.',
		target = 'Coasters', link = 'Try it' },
	{ month = 'April', name = 'References that don’t break', shot = 'archivebot',
		text = 'ArchiveBot automatically archives all references so the link will still work when the original page goes.',
		target = 'Special:Contributions/ArchiveBot', link = 'See its edits' },
	{ month = 'June', name = 'Site statistics', shot = 'statistics',
		text = 'Charts of how the wiki has grown and developed over time.',
		target = 'Coasterpedia:Statistics', link = 'See the numbers' },
	{ month = 'July', name = 'A new upload wizard', shot = 'wizard',
		text = 'Add your own photos, or bring them in from Flickr, Wikimedia Commons and Geograph.',
		target = 'Coasterpedia:Image Wizard', link = 'Upload a photo' },
	{ month = 'July', name = 'Automatic infobox photos', shot = 'infobox-photo',
		text = 'Photos are automatically added to the infobox.',
		target = 'Help:Uploading images', link = 'How uploading works' },
	{ month = 'July', name = 'A gallery on every page', shot = 'gallery',
		text = 'Pages end with an image gallery, starting with attraction pages, and now includes parks and product pages.',
		target = 'Alton Towers', link = 'See a park’s gallery' },
	{ month = 'August', name = 'Products and their variants', shot = 'products',
		text = 'Coaster, ride and water slide products each have their own infobox, with their variants.',
		target = 'FlyingSAUCER (ProSlide product)', link = 'See an example' },
	{ month = 'September', name = 'Attractions by year', shot = 'by-year',
		text = 'Simpler year pages with graphs, images, and clear statistics.',
		target = 'Attractions by year', link = 'Open it' },
	{ month = 'September', name = 'New maps', shot = 'maps',
		text = 'Park, country, company and product pages have maps you can filter by type.',
		target = 'Coasterpedia:Countries#Map', link = 'Open the map' },
	{ month = 'October', name = 'Coordinate picker', shot = 'coordinates',
		text = 'Park pages show attractions with missing coordinates and let you place the coordinates on a map.',
		target = 'Six Flags Qiddiya City', link = 'See an example' },
	{ month = 'October', name = 'Country pages', shot = 'countries',
		text = 'A new country page design with rankings, images, statistics, and a map.',
		target = 'United Kingdom', link = 'See an example' },
	{ month = 'October', name = 'Rankings from the articles', shot = 'rankings',
		text = 'New ranking pages that automatically generate with data from attraction infoboxes.',
		target = 'Rankings portal', link = 'See the rankings' },
	{ month = 'October', name = 'A free API for developers', shot = 'api',
		text = 'Apps and websites can use Coasterpedia’s data, with a free key.',
		url = 'https://developer.coasterpedia.net', link = 'Developer portal' },
	{ month = 'November', name = 'Photos in the attractions browser', shot = 'photos-view',
		text = 'Browse attractions as photo cards, or find the ones still missing a photo.',
		target = 'Coasters', link = 'Try it' },
}
