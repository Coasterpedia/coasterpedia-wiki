-- Real rows, pulled from coasterpedia.net on 2026-09-08, so the preview shows
-- the layout against the data it will actually meet.
--
-- Keyed by source table, because a card now runs one query per table and the
-- park table's rows are shaped differently from an attraction's — no Park
-- column, and the place has to come from Location/State/Country.
--
-- `parkDates` is what the suppression lookup gets back: the Opened (or Opening)
-- of every park an attraction row names. Parks with no date for that card come
-- back with an empty one, exactly as Cargo returns them, and a park whose title
-- does not resolve — [[Mirador]] here — simply has no row at all.
return {
opened = {
	Amusement_Parks = {
		{ PageTitle='Great Tides Waterpark', Name='Great Tides Waterpark', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='Great Tides Waterpark Render 2025.jpg', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Karls Erlebnis-Dorf Oberhausen', Name='Karls Erlebnis-Dorf Oberhausen', Location='Oberhausen, North Rhine-Westphalia', State='', Country='Germany', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Thrillz Indoor Adventure Amusement Park', Name='Thrillz Indoor Adventure Amusement Park', Location='Doraville', State='Georgia', Country='USA', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Spelen bij Beelen', Name='Spelen bij Beelen', Location='Rotterdam, Zuid-Holland', State='', Country='Netherlands', Image='', SortDate='2026-07-21', Prec='1' },
		-- A park that is a cruise ship: 'ship' sits in the country column.
		{ PageTitle='Legend of the Seas', Name='Legend of the Seas', Location='', State='', Country='ship', Image='', SortDate='2026-07-04', Prec='1' },
		{ PageTitle='Universal Kids Resort', Name='Universal Kids Resort', Location='Frisco', State='Texas', Country='USA', Image='', SortDate='2026-07-01', Prec='1' },
	},
	Roller_Coasters = {
		{ PageTitle='NightFlight Expedition', Name='NightFlight Expedition', Park='[[Dollywood]]', Location='Pigeon Forge', State='Tennessee', Country='USA', Image='NightFlight Expedition Vehicle.jpg', SortDate='2026-08-19', Prec='1' },
		{ PageTitle='Wilde Hilde', Name='Wilde Hilde', Park='[[Freizeit-Land Geiselwind]]', Location='Geiselwind, Bavaria', State='', Country='Germany', Image='Wilde Hilde (Schwaben Park) 01.jpg', SortDate='2026-08-02', Prec='1' },
		{ PageTitle='Speedblaze', Name='Speedblaze', Park='[[Dream Island]]', Location='Moscow', State='', Country='Russia', Image='', SortDate='2026-08-01', Prec='1' },
		{ PageTitle='Fast & Furious: Hollywood Drift (Universal Studios Hollywood)', Name='Fast & Furious: Hollywood Drift', Park='[[Universal Studios Hollywood]]', Location='Universal City', State='California', Country='USA', Image='Fast & Furious Hollywood Drift (Universal Studios Hollywood) 2026-04 52.jpg', SortDate='2026-07-27', Prec='1' },
		{ PageTitle='Roller Coaster (Prishtina Park)', Name='Roller Coaster', Park='[[Prishtina Park]]', Location='Pristina, Pristina', State='', Country='Kosovo', Image='', SortDate='2026-07-24', Prec='1' },
		-- These three opened with their park and never reach the card.
		{ PageTitle='Erdbeer-Raupenbahn (Karls Erlebnis-Dorf Oberhausen)', Name='Erdbeer-Raupenbahn', Park='[[Karls Erlebnis-Dorf Oberhausen]]', Location='Oberhausen, North Rhine-Westphalia', State='', Country='Germany', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Spinning Coaster (Thrillz Indoor Adventure Amusement Park)', Name='Spinning Coaster', Park='[[Thrillz Indoor Adventure Amusement Park]]', Location='Doraville', State='Georgia', Country='USA', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Knollis Mais Express (Karls Erlebnis-Dorf Oberhausen)', Name='Knollis Mais Express', Park='[[Karls Erlebnis-Dorf Oberhausen]]', Location='Oberhausen, North Rhine-Westphalia', State='', Country='Germany', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Maui’s Peak', Name='Maui’s Peak', Park='[[Tier- und Freizeitpark Thüle]]', Location='Friesoythe-Thüle, Lower Saxony', State='', Country='Germany', Image='', SortDate='2026-07-11', Prec='1' },
		{ PageTitle='Valtor', Name='Valtor', Park='[[Mandoria]]', Location='Rzgów, Łódzkie', State='', Country='Poland', Image='Valtor (Mandoria) Press Photo 04.jpg', SortDate='2026-07-10', Prec='1' },
	},
	Rides = {
		{ PageTitle='Anarchy', Name='Anarchy', Park='[[Kissel Entertainment]]', Location='', State='', Country='USA', Image='', SortDate='2026-08-20', Prec='1' },
		{ PageTitle='The Typhoons Eye', Name='The Typhoons Eye', Park='[[Tivoli Gardens]]', Location='Copenhagen, Sjælland', State='', Country='Denmark', Image='', SortDate='2026-08-15', Prec='1' },
		{ PageTitle='Free Fall (Dreamland Amusements)', Name='Free Fall', Park='[[Dreamland Amusements]]', Location='Traveling', State='', Country='USA', Image='', SortDate='2026-08-11', Prec='1' },
		{ PageTitle='Thor (Reithoffer Shows)', Name='Thor', Park='[[Reithoffer Shows]]', Location='Traveling', State='', Country='USA', Image='', SortDate='2026-08-06', Prec='1' },
		{ PageTitle='AI', Name='AI', Park='[[Dreamland Amusements]]', Location='Traveling', State='', Country='USA', Image='', SortDate='2026-08-04', Prec='1' },
		{ PageTitle='Rotor (Crealy Theme Park)', Name='Rotor', Park='[[Crealy Adventure Park & Resort]]', Location='Exeter, Devon, England', State='', Country='UK', Image='', SortDate='2026-07-31', Prec='1' },
		{ PageTitle='Kryptonite Collider', Name='Kryptonite Collider', Park='[[Warner Bros. World Abu Dhabi]]', Location='Abu Dhabi, Abu Dhabi', State='', Country='UAE', Image='', SortDate='2026-07-26', Prec='1' },
		{ PageTitle='Kong x Godzilla: The Ride', Name='Kong x Godzilla: The Ride', Park='[[Lotte World]]', Location='Jamsil-Dong, Songpa-Gu, Seoul', State='', Country='South Korea', Image='', SortDate='2026-07-24', Prec='1' },
		{ PageTitle='Quatsch mit Soße im Curryversum', Name='Quatsch mit Soße im Curryversum', Park='[[Karls Erlebnis-Dorf Oberhausen]]', Location='Oberhausen, North Rhine-Westphalia', State='', Country='Germany', Image='', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='LPG Rote Rübe - Feldbahn', Name='LPG Rote Rübe - Feldbahn', Park='[[Karls Erlebnis-Dorf Oberhausen]]', Location='Oberhausen, North Rhine-Westphalia', State='', Country='Germany', Image='', SortDate='2026-07-22', Prec='1' },
	},
	Water_Slides = {
		-- The eight that filled the card before parks were in it.
		{ PageTitle='Whitewater Dash', Name='Whitewater Dash', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Tropic Storm', Name='Tropic Storm', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Tropic Spiral', Name='Tropic Spiral', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Rapid Mat Racers', Name='Rapid Mat Racers', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Breakwater Blaster', Name='Breakwater Blaster', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Splash Cay', Name='Splash Cay', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Fearless Falls', Name='Fearless Falls', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='The Great Slide', Name='The Great Slide', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='Great Tides Waterpark Render 2025.jpg', SortDate='2026-09-04', Prec='1' },
		-- And the ones that were queued behind them.
		{ PageTitle='Rush (Mirador)', Name='Rush', Park='[[Mirador]]', Location='Krems an der Donau, Lower Austria', State='', Country='Austria', Image='', SortDate='2026-09-01', Prec='1' },
		{ PageTitle='The Crab', Name='The Crab', Park='[[Caribe Aquatic Park]]', Location='Salou, Tarragona, Catalonia', State='', Country='Spain', Image='', SortDate='2026-07-23', Prec='1' },
		{ PageTitle='Cyclone (Caribe Aquatic Park)', Name='Cyclone', Park='[[Caribe Aquatic Park]]', Location='Salou, Tarragona, Catalonia', State='', Country='Spain', Image='', SortDate='2026-07-23', Prec='1' },
		{ PageTitle='Runoff Rapids (Water World Colorado)', Name='Runoff Rapids', Park='[[Water World Colorado]]', Location='Federal Heights', State='Colorado', Country='USA', Image='Marmot Mayhem & Runoff Rapids (Water World Colorado) 2026 01.png', SortDate='2026-07-16', Prec='1' },
		{ PageTitle='Aspen Falls', Name='Aspen Falls', Park='[[Water World Colorado]]', Location='Federal Heights', State='Colorado', Country='USA', Image='Aspen Falls & Columbine Cascade & Marmot Mayhem & Runoff Rapids (Water World Colorado) 2026 01.png', SortDate='2026-07-16', Prec='1' },
		{ PageTitle='Grizzy Gorge', Name='Grizzly Gorge', Park='[[Water World Colorado]]', Location='Federal Heights', State='Colorado', Country='USA', Image='', SortDate='2026-07-16', Prec='1' },
	},
	parkDates = {
		{ PageTitle='Great Tides Waterpark', SortDate='2026-09-04', Prec='1' },
		{ PageTitle='Karls Erlebnis-Dorf Oberhausen', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Thrillz Indoor Adventure Amusement Park', SortDate='2026-07-22', Prec='1' },
		{ PageTitle='Caribe Aquatic Park', SortDate='2002-01-01', Prec='3' },
		{ PageTitle='Crealy Adventure Park & Resort', SortDate='1989-01-01', Prec='3' },
		{ PageTitle='Dollywood', SortDate='1961-01-01', Prec='3' },
		{ PageTitle='Dream Island', SortDate='2020-02-29', Prec='1' },
		{ PageTitle='Freizeit-Land Geiselwind', SortDate='1969-06-29', Prec='1' },
		{ PageTitle='Lotte World', SortDate='1989-07-12', Prec='1' },
		{ PageTitle='Mandoria', SortDate='2021-07-08', Prec='1' },
		{ PageTitle='Tier- und Freizeitpark Thüle', SortDate='1965-01-01', Prec='3' },
		{ PageTitle='Tivoli Gardens', SortDate='1843-01-01', Prec='3' },
		{ PageTitle='Universal Studios Hollywood', SortDate='1964-06-15', Prec='1' },
		{ PageTitle='Warner Bros. World Abu Dhabi', SortDate='2018-07-25', Prec='1' },
		{ PageTitle='Water World Colorado', SortDate='1980-06-14', Prec='1' },
	},
},
soon = {
	Amusement_Parks = {
		{ PageTitle='Frognerbadet', Name='Frognerbadet', Location='Oslo, Oslo', State='', Country='Norway', Image='Frognerbadet 2024 01.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Bibi & Tina Freizeitpark', Name='Bibi & Tina Freizeitpark', Location='Wustermark, Brandenburg', State='', Country='Germany', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Oasis at Lakeport', Name='Oasis at Lakeport', Location='Osage Beach', State='Missouri', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Liseberg Oceana', Name='Liseberg Oceana', Location='Gothenburg, Västra Götaland, Sweden', State='', Country='Sweden', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Cacau Park', Name='Cacau Park', Location='Sorocaba, São Paulo', State='', Country='Brazil', Image='', SortDate='2027-12-01', Prec='2' },
		{ PageTitle='Therme Manchester', Name='Therme Manchester', Location='Stretford, Greater Manchester, England', State='', Country='UK', Image='Therme Manchester site.jpg', SortDate='2028-01-01', Prec='3' },
		{ PageTitle='Viva Mundo', Name='Viva Mundo', Location='Santarém, Distrito de Santarém', State='', Country='Portugal', Image='', SortDate='2030-04-29', Prec='1' },
	},
	Roller_Coasters = {
		{ PageTitle='Bettys Beerchen Boomerang (Karls Erlebnis-Dorf Elstal)', Name='Bettys Beerchen Boomerang', Park='[[Karls Erlebnis-Dorf Elstal]]', Location='Wustermark, Brandenburg', State='', Country='Germany', Image='', SortDate='2026-10-17', Prec='1' },
		-- No country recorded: the subtitle falls back to the park alone.
		{ PageTitle='Unknown (Salitre Magico Vekoma Whirlwind)', Name='Unknown', Park='[[Salitre Magico]]', Location='Guadalupe, Nuevo León, Mexico', State='', Country='', Image='', SortDate='2026-12-01', Prec='2' },
		{ PageTitle='Unknown (Belantis)', Name='Unknown', Park='[[Belantis]]', Location='Leipzig, Saxony', State='', Country='Germany', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Unknown Raptor Track (Family Kingdom Amusement Park)', Name='Unknown', Park='[[Family Kingdom]]', Location='Myrtle Beach', State='South Carolina', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Supersonic 1887', Name='Supersonic 1887', Park='[[Nigloland]]', Location='Dolancourt, Grand Est', State='', Country='France', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Massai', Name='Massai', Park='[[Conny-Land]]', Location='Lipperswil, Thurgau', State='', Country='Switzerland', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Sky Hawk (Six Flags Great America)', Name='Sky Hawk', Park='[[Six Flags Great America]]', Location='Gurnee', State='Illinois', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Serpent\'s Curse', Name='Serpent\'s Curse', Park='[[Paultons Park]]', Location='Romsey, Hampshire, England', State='', Country='UK', Image='Serpent\'sCurseUnderConstruction.jpg', SortDate='2027-01-01', Prec='3' },
	},
	Rides = {
		{ PageTitle='Ravenring', Name='Ravenring', Park='[[Efteling]]', Location='Kaatsheuvel, North Brabant', State='', Country='Netherlands', Image='', SortDate='2026-12-01', Prec='1' },
		{ PageTitle='Antonio\'s Fiesta de Encanto', Name='Antonio\'s Fiesta de Encanto', Park='[[Disney\'s Animal Kingdom]]', Location='Lake Buena Vista', State='Florida', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		-- Cacau Park opens in December 2027; these two are pencilled in for the
		-- year. Different date, so they are not the park's own opening.
		{ PageTitle='Unknown Rockin\' Tug (Cacau Park)', Name='Unknown', Park='[[Cacau Park]]', Location='Sorocaba, São Paulo', State='', Country='Brazil', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Unknown Monorail (Cacau Park)', Name='Unknown', Park='[[Cacau Park]]', Location='Sorocaba, São Paulo', State='', Country='Brazil', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Unknown Booster (Oasis at Lakeport)', Name='Unknown', Park='[[Oasis at Lakeport]]', Location='Osage Beach', State='Missouri', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Plankton Power', Name='Plankton Power', Park='[[Bobbejaanland]]', Location='Lichtaart, Antwerp, Flemish Region', State='', Country='Belgium', Image='', SortDate='2027-01-01', Prec='3' },
	},
	Water_Slides = {
		{ PageTitle='Kelp Kraze', Name='Kelp Kraze', Park='[[Knott\'s Soak City]]', Location='Beuna Vista', State='California', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Hydra (Liseberg Oceana)', Name='Hydra', Park='[[Liseberg Oceana]]', Location='Gothenburg, Västra Götaland, Sweden', State='', Country='Sweden', Image='Liseberg Oceana 2024 02.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Serpent (Liseberg Oceana)', Name='Serpent', Park='[[Liseberg Oceana]]', Location='Gothenburg, Västra Götaland, Sweden', State='', Country='Sweden', Image='Liseberg Oceana 2024 03.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Abyss (Liseberg Oceana)', Name='Abyss', Park='[[Liseberg Oceana]]', Location='Gothenburg, Västra Götaland, Sweden', State='', Country='Sweden', Image='Liseberg Oceana 2024 03.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Rex', Name='Rex', Park='[[Liseberg Oceana]]', Location='Gothenburg, Västra Götaland, Sweden', State='', Country='Sweden', Image='Liseberg Oceana 2024 01.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='110m Skliene (Frognerbadet)', Name='110m Skliene', Park='[[Frognerbadet]]', Location='Oslo, Oslo', State='', Country='Norway', Image='Frognerbadet 2024 06.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='114m Skliene (Frognerbadet)', Name='114m Skliene', Park='[[Frognerbadet]]', Location='Oslo, Oslo', State='', Country='Norway', Image='Frognerbadet 2024 09.jpg', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Coral Craze', Name='Coral Craze', Park='[[Knott\'s Soak City]]', Location='Beuna Vista', State='California', Country='USA', Image='', SortDate='2027-01-01', Prec='3' },
	},
	parkDates = {
		{ PageTitle='Frognerbadet', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Liseberg Oceana', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Oasis at Lakeport', SortDate='2027-01-01', Prec='3' },
		{ PageTitle='Cacau Park', SortDate='2027-12-01', Prec='2' },
		-- The rest are long open and have no Opening date at all; Cargo hands
		-- back the empty string rather than omitting the column.
		{ PageTitle='Efteling', SortDate='', Prec='' },
		{ PageTitle='Nigloland', SortDate='', Prec='' },
		{ PageTitle='Paultons Park', SortDate='', Prec='' },
		{ PageTitle='Knott\'s Soak City', SortDate='', Prec='' },
		{ PageTitle='Bobbejaanland', SortDate='', Prec='' },
		{ PageTitle='Six Flags Great America', SortDate='', Prec='' },
	},
},
created = {
	-- Not from the 2026-09-08 pull: placed among its own slides, so the card
	-- has to show both the park and the slides written up the same evening.
	Amusement_Parks = {
		{ PageTitle='Great Tides Waterpark', Name='Great Tides Waterpark', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:48:00' },
	},
	Roller_Coasters = {
		{ PageTitle='Choco Express', Name='Choco Express', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 15:50:09' },
		{ PageTitle='Speedy Nuts', Name='Speedy Nuts', Park='[[Papéa Parc]]', Location='Yvré-l\'Evêque, Pays de la Loire', State='', Country='France', Image='', SortDate='2026-09-08 15:39:32' },
		-- A park named in plain text rather than as a link.
		{ PageTitle='Kuhnos Farm', Name='Kuhnos Farm', Park='Antonio Weber', Location='Travelling', State='', Country='Germany', Image='', SortDate='2026-09-08 13:48:43' },
		{ PageTitle='Caterpillar (Chistyakovskaya Roshcha)', Name='Caterpillar', Park='Chistyakovskaya Roshcha', Location='Krasnodar', State='Krasnodar Krai', Country='Russia', Image='', SortDate='2026-09-08 08:29:02' },
		-- A piped link: the subtitle shows the display text, not the target.
		{ PageTitle='Bud Worm', Name='Bud Worm', Park='[[Joy Land (Iraq)|Joy Land]]', Location='Baghdad', State='', Country='Iraq', Image='', SortDate='2026-09-08 07:57:56' },
		{ PageTitle='Bobsled (Santa\'s Village; USA-California-Skyforest)', Name='Bobsled', Park='[[SkyPark at Santa\'s Village|Santa\'s Village]]', Location='Skyforest', State='California', Country='USA', Image='', SortDate='2026-09-07 22:32:26' },
	},
	Rides = {
		{ PageTitle='Stratosfear', Name='Stratosfear', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 19:20:23' },
		{ PageTitle='Invader (Rainbow\'s End)', Name='Invader', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 19:12:09' },
		{ PageTitle='Power Surge (Rainbow\'s End)', Name='Power Surge', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 17:34:59' },
		{ PageTitle='Jumpin\' Star (Rainbow\'s End)', Name='Jumpin\' Star', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 16:17:23' },
		{ PageTitle='Car Wash Convoy', Name='Car Wash Convoy', Park='[[Rainbow\'s End]]', Location='Manukau City, Auckland', State='', Country='New Zealand', Image='', SortDate='2026-09-08 15:51:49' },
	},
	Water_Slides = {
		{ PageTitle='Whitewater Dash', Name='Whitewater Dash', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:55:19' },
		{ PageTitle='Tropic Storm', Name='Tropic Storm', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:50:02' },
		{ PageTitle='Tropic Spiral', Name='Tropic Spiral', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:46:18' },
		{ PageTitle='Splash Cay', Name='Splash Cay', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:30:57' },
		{ PageTitle='Rapid Mat Racers', Name='Rapid Mat Racers', Park='[[Great Tides Waterpark]]', Location='Great Stirrup Cay', State='', Country='Bahamas', Image='', SortDate='2026-09-08 20:24:25' },
	},
},
}
