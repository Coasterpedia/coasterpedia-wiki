/**
 * site-year-mine.js
 *
 * "Your year" for a signed-in editor, built in the browser from the public
 * API: their contributions, the upload log, the thanks log, and the "by name"
 * category of every article they edited (which says what type it is). No
 * Cargo, and nothing is stored: it is counted again each time the page opens.
 *
 * summarise() is pure, so the node harness can check it.
 */
'use strict';

var track = require( './site-year-track.js' );
var card = require( './site-year-card.js' );

var MONTHS = track.MONTHS;
var fmt = track.fmt;

var CATEGORIES = {
	'Category:Roller coasters by name': 'coaster',
	'Category:Alpine coasters by name': 'coaster',
	'Category:Powered coasters by name': 'coaster',
	'Category:Rides by name': 'ride',
	'Category:Water slides by name': 'slide'
};

var TYPE_WORDS = {
	coaster: { withArticle: 'a roller coaster', plural: 'roller coasters' },
	ride: { withArticle: 'a ride', plural: 'rides' },
	slide: { withArticle: 'a water slide', plural: 'water slides' }
};

function longDate( iso ) {
	var d = new Date( iso.slice( 0, 10 ) + 'T00:00:00Z' );
	return d.getUTCDate() + ' ' + MONTHS[ d.getUTCMonth() ];
}

function shortDate( iso ) {
	var d = new Date( iso.slice( 0, 10 ) + 'T00:00:00Z' );
	return d.getUTCDate() + ' ' + MONTHS[ d.getUTCMonth() ].slice( 0, 3 );
}

/**
 * Everything "Your year" says, from what the API returned.
 *   contribs: [{ timestamp, title, pageid, ns, new }] oldest first
 *   kinds:    { pageid: 'coaster'|'ride'|'slide'|undefined }
 *   redirects:{ pageid: true } for pages that are redirects now
 *   months:   how many months the year has run (12 once it is over)
 */
function summarise( contribs, kinds, redirects, months ) {
	var perMonth = [];
	for ( var m = 0; m < months; m++ ) {
		perMonth.push( 0 );
	}
	var days = {};
	var byType = { coaster: 0, ride: 0, slide: 0 };
	var started = 0;
	contribs.forEach( function ( c ) {
		var month = Number( c.timestamp.slice( 5, 7 ) ) - 1;
		if ( month < months ) {
			perMonth[ month ]++;
		}
		var day = c.timestamp.slice( 0, 10 );
		days[ day ] = ( days[ day ] || 0 ) + 1;
		var kind = kinds[ c.pageid ];
		if ( kind ) {
			byType[ kind ]++;
		}
		if ( c.new && c.ns === 0 && !redirects[ c.pageid ] ) {
			started++;
		}
	} );

	var dayList = Object.keys( days ).sort();
	var busiest = null;
	dayList.forEach( function ( d ) {
		if ( !busiest || days[ d ] > busiest.count ) {
			busiest = { day: d, count: days[ d ] };
		}
	} );
	var streak = 0, run = 0, prev = null;
	dayList.forEach( function ( d ) {
		var t = Date.parse( d + 'T00:00:00Z' );
		run = prev !== null && t - prev === 86400000 ? run + 1 : 1;
		streak = Math.max( streak, run );
		prev = t;
	} );

	var type = null;
	[ 'coaster', 'ride', 'slide' ].forEach( function ( k ) {
		if ( byType[ k ] > 0 && ( !type || byType[ k ] > byType[ type ] ) ) {
			type = k;
		}
	} );

	return {
		edits: contribs.length,
		months: perMonth,
		stats: track.stats( perMonth ),
		days: dayList.length,
		streak: streak,
		busiest: busiest,
		first: contribs.length ? { timestamp: contribs[ 0 ].timestamp, title: contribs[ 0 ].title } : null,
		started: started,
		type: type,
		byType: byType
	};
}

/** "one in every 7", or "most of" when there's no smaller way to say it. */
function shareOf( mine, people ) {
	if ( !people || !mine ) {
		return null;
	}
	var n = Math.round( people / mine );
	if ( n <= 1 ) {
		return 'most of the edits';
	}
	return 'one in every ' + fmt( n ) + ' of the edits';
}

function h( tag, cls, text ) {
	var node = document.createElement( tag );
	if ( cls ) {
		node.className = cls;
	}
	if ( text !== undefined ) {
		node.textContent = text;
	}
	return node;
}

function link( title, text ) {
	var a = h( 'a', '', text );
	a.href = mw.util.getUrl( title );
	return a;
}

// ── Fetching ─────────────────────────────────────────────────────────────

function all( api, params, key, onBatch ) {
	var out = [];
	function next( cont ) {
		return api.get( Object.assign( { action: 'query', formatversion: 2 }, params, cont ) ).then( function ( r ) {
			var rows = ( r.query && r.query[ key ] ) || [];
			out = out.concat( rows );
			if ( onBatch ) {
				onBatch( out.length );
			}
			return r.continue ? next( r.continue ) : out;
		} );
	}
	return next( {} );
}

function fetchAll( api, user, year, onCount ) {
	var start = year + '-01-01T00:00:00Z', end = ( year + 1 ) + '-01-01T00:00:00Z';
	var contribs = all( api, {
		list: 'usercontribs', ucuser: user, ucstart: start, ucend: end, ucdir: 'newer',
		uclimit: 'max', ucprop: 'ids|title|timestamp|flags'
	}, 'usercontribs', onCount );
	var uploads = all( api, {
		list: 'logevents', letype: 'upload', leaction: 'upload/upload', leuser: user,
		lestart: start, leend: end, ledir: 'newer', lelimit: 'max', leprop: 'ids'
	}, 'logevents' );
	var thanked = all( api, {
		list: 'logevents', letype: 'thanks', letitle: 'User:' + user,
		lestart: start, leend: end, ledir: 'newer', lelimit: 'max', leprop: 'user'
	}, 'logevents' );
	var sent = all( api, {
		list: 'logevents', letype: 'thanks', leuser: user,
		lestart: start, leend: end, ledir: 'newer', lelimit: 'max', leprop: 'ids'
	}, 'logevents' );
	var step = mw.user.getRights().then( function ( rights ) {
		return rights.indexOf( 'apihighlimits' ) !== -1 ? 500 : 50;
	} );
	var pages = $.when( contribs, step ).then( function ( rows, size ) {
		var ids = [];
		var seen = {};
		rows.forEach( function ( c ) {
			if ( c.ns === 0 && !seen[ c.pageid ] ) {
				seen[ c.pageid ] = true;
				ids.push( c.pageid );
			}
		} );
		var kinds = {}, redirects = {};
		var batches = [];
		for ( var i = 0; i < ids.length; i += size ) {
			batches.push( ids.slice( i, i + size ) );
		}
		// Four requests at a time: quick for a busy editor, gentle on the server.
		var queue = batches.slice();
		function worker() {
			var batch = queue.shift();
			if ( !batch ) {
				return $.Deferred().resolve().promise();
			}
			return all( api, {
				pageids: batch.join( '|' ), prop: 'info|categories',
				clcategories: Object.keys( CATEGORIES ).join( '|' ), cllimit: 'max'
			}, 'pages' ).then( function ( rows ) {
				rows.forEach( function ( p ) {
					if ( p.redirect ) {
						redirects[ p.pageid ] = true;
					}
					( p.categories || [] ).forEach( function ( c ) {
						if ( CATEGORIES[ c.title ] && !kinds[ p.pageid ] ) {
							kinds[ p.pageid ] = CATEGORIES[ c.title ];
						}
					} );
				} );
				return worker();
			} );
		}
		return $.when( worker(), worker(), worker(), worker() ).then( function () {
			return { kinds: kinds, redirects: redirects };
		} );
	} );
	return $.when( contribs, uploads, thanked, sent, pages );
}

// ── Drawing ──────────────────────────────────────────────────────────────

function statCell( grid, label, value, detail ) {
	var cell = h( 'div', 'sy-stat' );
	cell.appendChild( h( 'span', 'sy-stat__label', label ) );
	cell.appendChild( h( 'span', 'sy-stat__value', value ) );
	cell.appendChild( h( 'span', 'sy-stat__detail', detail ) );
	grid.appendChild( cell );
}

function trackMount( vals, words ) {
	var mount = h( 'div', 'sy-track' );
	mount.appendChild( h( 'p', 'sy-track__words', words ) );
	return mount;
}

function monthWords( vals ) {
	return 'Your edits each month: ' + vals.map( function ( v, i ) {
		return MONTHS[ i ] + ' ' + fmt( v );
	} ).join( ', ' ) + '.';
}

function renderEmpty( section, user, year ) {
	section.textContent = '';
	section.appendChild( h( 'p', 'sy-eyebrow', 'Signed in as ' + user ) );
	section.appendChild( h( 'h2', 'sy-title sy-title--mine', 'Your ride hasn’t been built yet' ) );
	var mount = trackMount( null, '' );
	section.appendChild( mount );
	track.draw( mount, null, 'ghost', 'edits' );
	section.appendChild( h( 'p', 'sy-lede', 'You didn’t edit Coasterpedia in ' + year + '. If you rode something new this year, add a photo of it, and your ' + ( year + 1 ) + ' ride starts there.' ) );
	var buttons = h( 'div', 'sy-buttons' );
	var add = link( 'Special:Upload', 'Add a photo' );
	add.className = 'sy-button sy-button--primary';
	buttons.appendChild( add );
	buttons.appendChild( link( 'Coasters', 'Find an attraction that needs one' ) );
	section.appendChild( buttons );
}

function render( section, user, year, s, extra ) {
	var look = s.type || 'plain';
	section.textContent = '';
	section.appendChild( h( 'p', 'sy-eyebrow', 'Signed in as ' + user + '. Only you see this part until you share it.' ) );
	var title = s.type ? 'Your year as ' + TYPE_WORDS[ s.type ].withArticle : 'Your year on Coasterpedia';
	section.appendChild( h( 'h2', 'sy-title sy-title--mine', title ) );
	if ( s.type ) {
		var line = h( 'p', 'sy-swatch-line' );
		var swatch = h( 'span', 'sy-swatch sy-swatch--' + s.type );
		swatch.setAttribute( 'aria-hidden', 'true' );
		line.appendChild( swatch );
		line.appendChild( h( 'span', '', 'You edited ' + TYPE_WORDS[ s.type ].plural + ' more than any other type.' ) );
		section.appendChild( line );
	}

	var mount = trackMount( s.months, monthWords( s.months ) );
	section.appendChild( mount );
	var g = track.draw( mount, s.months, look, 'edits' );

	var sign = h( 'div', 'sy-sign' );
	sign.appendChild( h( 'h3', 'sy-sign__title', 'Your ride stats' ) );
	var grid = h( 'div', 'sy-sign__grid' );
	var st = s.stats;
	statCell( grid, 'Height', fmt( st.height.value ), 'edits in ' + MONTHS[ st.height.index - 1 ] + ', your peak' );
	if ( st.drop.from ) {
		statCell( grid, 'Biggest drop', fmt( st.drop.value ), 'fewer edits, ' + MONTHS[ st.drop.from - 1 ] + ' to ' + MONTHS[ st.drop.from ] );
	} else {
		statCell( grid, 'Biggest drop', '0', 'every month was busier than the last' );
	}
	statCell( grid, 'Top speed', fmt( s.busiest.count ), ( s.busiest.count === 1 ? 'edit' : 'edits' ) + ' in one day, on ' + longDate( s.busiest.day ) );
	statCell( grid, 'Airtime hills', fmt( st.hills.length ), st.hills.length ? listText( st.hills.map( function ( i ) {
		return MONTHS[ i - 1 ];
	} ) ) : 'none this year' );
	statCell( grid, 'Ride time', fmt( s.days ), ( s.days === 1 ? 'day' : 'days' ) + ' you edited' + ( s.streak > 1 ? ', ' + fmt( s.streak ) + ' of them in a row' : '' ) );
	var opened = h( 'div', 'sy-stat' );
	opened.appendChild( h( 'span', 'sy-stat__label', 'Opened' ) );
	opened.appendChild( h( 'span', 'sy-stat__value', shortDate( s.first.timestamp ) ) );
	var detail = h( 'span', 'sy-stat__detail', 'your first edit, on ' );
	detail.appendChild( link( s.first.title, s.first.title ) );
	opened.appendChild( detail );
	grid.appendChild( opened );
	sign.appendChild( grid );

	var summary = h( 'p', 'sy-summary' );
	var share = shareOf( s.edits, extra.peopleEdits );
	summary.append(
		'Your ',
		h( 'strong', '', fmt( s.edits ) + ( s.edits === 1 ? ' edit' : ' edits' ) ),
		share ? ' ' + ( s.edits === 1 ? 'was ' : 'were ' ) + share + ' people made on Coasterpedia in ' + year + '.' : '.',
		' You also started ',
		h( 'strong', '', fmt( s.started ) + ( s.started === 1 ? ' article' : ' articles' ) ),
		' and uploaded ',
		h( 'strong', '', fmt( extra.photos ) + ( extra.photos === 1 ? ' photo' : ' photos' ) ),
		'.'
	);
	sign.appendChild( summary );
	section.appendChild( sign );

	if ( extra.thanked.length || extra.sent ) {
		var who = h( 'div', 'sy-who' );
		who.appendChild( h( 'h3', 'sy-h3', 'Who came along for the ride' ) );
		var panel = h( 'div', 'sy-thanks-panel' );
		panel.appendChild( h( 'span', 'sy-thanks-panel__value', fmt( extra.thanked.length ) ) );
		var words = h( 'span', 'sy-thanks-panel__words' );
		var line1 = h( 'span', 'sy-thanks-panel__line' );
		line1.append( extra.thanked.length === 1 ? 'thank for your edits' : 'thanks for your edits' );
		var people = byPerson( extra.thanked );
		if ( people.length ) {
			line1.append( ', ' );
			people.slice( 0, 4 ).forEach( function ( p, i, list ) {
				if ( i > 0 ) {
					line1.append( i === list.length - 1 && people.length <= 4 ? ' and ' : ', ' );
				}
				line1.append( fmt( p.count ) + ' from ', link( 'User:' + p.name, p.name ) );
			} );
			if ( people.length > 4 ) {
				line1.append( ' and ' + fmt( people.length - 4 ) + ' more' );
			}
		}
		words.appendChild( line1 );
		words.appendChild( h( 'span', 'sy-thanks-panel__sent', extra.sent ?
			'You sent ' + fmt( extra.sent ) + ( extra.sent === 1 ? ' thank' : ' thanks' ) + ' of your own.' :
			'You can thank someone for an edit from the page’s history.' ) );
		panel.appendChild( words );
		who.appendChild( panel );
		section.appendChild( who );
	}

	var photo = h( 'div', 'sy-photo' );
	photo.appendChild( h( 'h3', 'sy-h3', 'Your on-ride photo' ) );
	photo.appendChild( h( 'p', 'sy-sub', 'Every good ride has one. Share it or save it. It shows your username and these numbers, nothing else.' ) );
	var holder = h( 'div', 'sy-photo__frame' );
	photo.appendChild( holder );
	var buttons = h( 'div', 'sy-buttons' );
	photo.appendChild( buttons );
	section.appendChild( photo );
	card.mount( holder, buttons, {
		user: user, year: year, type: s.type, months: s.months,
		edits: s.edits, started: s.started, photos: extra.photos, days: s.days
	} );

	section.appendChild( h( 'p', 'sy-fineprint', 'We worked this out from your contributions, the upload log and the thanks log when you opened this page. It counts edits from 1 January to 31 December ' + year + '. Edits to pages that were later deleted aren’t counted.' ) );
	return g;
}

function listText( items ) {
	if ( items.length < 2 ) {
		return items.join( '' );
	}
	return items.slice( 0, -1 ).join( ', ' ) + ' and ' + items[ items.length - 1 ];
}

function byPerson( events ) {
	var counts = {};
	events.forEach( function ( e ) {
		if ( e.user ) {
			counts[ e.user ] = ( counts[ e.user ] || 0 ) + 1;
		}
	} );
	return Object.keys( counts ).map( function ( name ) {
		return { name: name, count: counts[ name ] };
	} ).sort( function ( a, b ) {
		return b.count - a.count || ( a.name < b.name ? -1 : 1 );
	} );
}

/** Replace the logged-out invitation in `section` with the reader's year. */
function start( section ) {
	var user = mw.config.get( 'wgUserName' );
	var year = Number( section.getAttribute( 'data-sy-year' ) );
	var peopleEdits = Number( section.getAttribute( 'data-sy-people-edits' ) );
	var now = new Date();
	var months = now.getUTCFullYear() > year ? 12 : now.getUTCMonth() + 1;

	section.textContent = '';
	section.appendChild( h( 'p', 'sy-eyebrow', 'Signed in as ' + user ) );
	section.appendChild( h( 'h2', 'sy-title sy-title--mine', 'Your ' + year ) );
	var loading = h( 'p', 'sy-lede', 'Counting your edits.' );
	loading.setAttribute( 'aria-live', 'polite' );
	section.appendChild( loading );
	section.setAttribute( 'aria-busy', 'true' );

	fetchAll( new mw.Api(), user, year, function ( n ) {
		loading.textContent = 'Counting your edits: ' + fmt( n ) + ' so far.';
	} ).then( function ( contribs, uploads, thanked, sent, pages ) {
		section.removeAttribute( 'aria-busy' );
		if ( !contribs.length ) {
			renderEmpty( section, user, year );
			return;
		}
		var s = summarise( contribs, pages.kinds, pages.redirects, months );
		render( section, user, year, s, {
			peopleEdits: peopleEdits, photos: uploads.length, thanked: thanked, sent: sent.length
		} );
	}, function () {
		section.removeAttribute( 'aria-busy' );
		loading.textContent = 'We couldn’t count your edits just now. Reload the page to try again.';
	} );
}

module.exports = { start: start, summarise: summarise, shareOf: shareOf, byPerson: byPerson };
