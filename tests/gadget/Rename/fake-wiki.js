/*
 * A fake wiki for the Rename dialog, shared by dialog_tests.js (node) and
 * preview.html (browser). Holds Sydney Action Park and its fifteen slides as
 * they were on 2026-10-16 (fixtures/), the day after the park's own move:
 * every slide still links [[Raging Waters Sydney]], now a redirect.
 *
 * With opts.before it is the wiki before that move instead: the park is
 * still Raging Waters Sydney (rev 481867), for renaming the park itself.
 *
 * Answers the calls the dialog makes: revisions (following redirects, with
 * a page's own redirects listed), cargoquery for the park's attractions,
 * a manufacturer's products and the attractions built by either, backlinks,
 * categoryinfo, categorymembers (hand-written tags only: an infobox's
 * categories aren't modelled), move, edit, purge. Links are each page's wikitext
 * links; a navplate's aren't modelled, since the dialog only reads wikitext
 * ones.
 */
( function ( root ) {
	'use strict';

	const SLIDES = [ '360 Rush', 'Aqua Tube (Raging Waters Sydney)', 'Bombora (Raging Waters Sydney)', 'Breakers',
		'Curler', 'Double BOWLSeye', 'H2Go Racers', 'Half Pipe (Raging Waters Sydney)',
		'Junior Slides (Raging Waters Sydney)', 'Riptide (Raging Waters Sydney)', 'T5',
		'Tantrum (Raging Waters Sydney)', 'Tropical Cyclone (Raging Waters Sydney)', 'Typhoon (Raging Waters Sydney)',
		'Whirlwind (Raging Waters Sydney)' ];
	const PARK = 'Sydney Action Park';
	const OLD_PARK = 'Raging Waters Sydney';

	/**
	 * @param {Object} wt       rename-wikitext.js
	 * @param {Object} fixtures title → wikitext, for PARK, OLD_PARK and every SLIDES title
	 * @param {Object} [opts]   { say, delay, failMove: title, taken: [titles], before,
	 *                          linkLimit: links updates a minute; the dialog waiting it out
	 *                          is the next request after one that ran out }
	 */
	function makeFakeWiki( wt, fixtures, opts ) {
		opts = opts || {};
		const log = [];
		const say = opts.say || function () {};
		let nextId = 57000;
		let linkBudget = opts.linkLimit;
		let starved = false;
		const pages = {}; // title → { id, ns, text }

		function nsOf( title ) {
			const m = /^(Talk|User|User talk|File|Template|Category):/.exec( title );
			return m ? { Talk: 1, User: 2, 'User talk': 3, File: 6, Template: 10, Category: 14 }[ m[ 1 ] ] : 0;
		}
		function put( title, text ) {
			if ( pages[ title ] ) { pages[ title ].text = text; } else {
				pages[ title ] = { id: nextId++, ns: nsOf( title ), text: text };
			}
		}
		function redirectTarget( title ) {
			const m = /^#REDIRECT\s*\[\[:?([^\]|#]+)/i.exec( ( pages[ title ] || {} ).text || '' );
			return m ? wt.titleKey( m[ 1 ] ) : null;
		}

		const park = opts.before ? OLD_PARK : PARK;
		Object.keys( fixtures ).forEach( function ( t ) {
			if ( t !== PARK && t !== OLD_PARK ) { put( t, fixtures[ t ] ); }
		} );
		put( park, fixtures[ park ] );
		if ( !opts.before ) { put( OLD_PARK, '#REDIRECT [[' + PARK + ']]' ); }
		put( 'Wet\'n\'Wild Sydney', '#REDIRECT [[' + park + ']]' );
		// What links the park besides its slides: a navbox, a list, a photo.
		put( 'Template:Parques Reunidos', '{{Navplate\n|list2 = [[Mirabeach]][[' + OLD_PARK + ']][[Tropical Islands]]\n}}' );
		put( 'Australia', 'Water parks: [[' + OLD_PARK + ']].' );
		put( 'File:Wet \'n\' Wild Sydney 2015 01.jpg', '{{Image documentation\n|park=' + OLD_PARK +
			'\n|author=[[' + OLD_PARK + ']]\n}}\n[[Category:' + OLD_PARK + ']]' );
		put( 'Category:' + OLD_PARK, '{{amusement park picture category}}' );
		// Other attractions elsewhere, so a new name can collide.
		( opts.taken || [ 'Tornado', 'Cyclone' ] ).forEach( function ( t ) {
			put( t, '{{Infobox ride\n|name = ' + t + '\n|park = [[Elsewhere]]\n}}' );
		} );

		function linksFrom( title ) {
			const out = new Set();
			const re = /\[\[\s*:?([^[\]|#\n]*)/g;
			let m;
			while ( ( m = re.exec( pages[ title ].text ) ) ) { out.add( wt.titleKey( m[ 1 ] ) ); }
			return out;
		}

		function parkOf( title ) {
			const a = wt.readAttraction( pages[ title ].text );
			return a.error || !a.park ? null : a.park.target;
		}

		// The links in one infobox param, as titles.
		function paramLinks( title, param ) {
			const m = new RegExp( '\\|\\s*' + param + '\\s*=([^\\n]*)' ).exec( pages[ title ].text );
			const out = [];
			const re = /\[\[([^\]|#]+)/g;
			let l;
			while ( m && ( l = re.exec( m[ 1 ] ) ) ) { out.push( wt.titleKey( l[ 1 ] ) ); }
			return out;
		}

		// Hand-written [[Category:X]] tags, as category titles.
		function categoriesOf( title ) {
			const out = [];
			const re = /\[\[\s*[Cc]ategory\s*:([^\]|]+)/g;
			let m;
			while ( ( m = re.exec( pages[ title ].text ) ) ) { out.push( 'Category:' + wt.titleKey( m[ 1 ] ) ); }
			return out;
		}

		const TABLES = { Water_Slides: 'infobox water slide', Rides: 'infobox ride', Roller_Coasters: 'infobox roller coaster',
			Water_Slide_Products: 'infobox water slide product', Ride_Products: 'infobox ride product',
			Roller_Coaster_Products: 'infobox coaster product' };

		function statusOf( title ) {
			const m = /\|\s*status\s*=\s*([^\n|]*)/.exec( pages[ title ].text );
			return m ? m[ 1 ].trim() : '';
		}

		function jq( value, code, info ) {
			const delay = opts.delay || 0;
			return { then: function ( ok, fail ) {
				return new Promise( function ( r ) { setTimeout( r, delay ); } ).then( function () {
					return code ? fail( code, { error: { code: code, info: info || code } } ) : ok( value );
				} );
			} };
		}

		function Api() {}
		Api.prototype.get = function ( p ) {
			log.push( { get: p } );
			if ( p.action === 'cargoquery' ) {
				// Every [[Title]] the where clause names, in the column it names.
				const named = new Set();
				const re = /\[\[([^\]|]+?)(?:\]\]|\|)/g;
				let m;
				while ( ( m = re.exec( p.where ) ) ) { named.add( m[ 1 ].replace( /\\(.)/g, '$1' ) ); }
				const column = /^_pageNamespace=0 AND \(Manufacturer /.test( p.where ) ? 'manufacturer' :
					/^_pageNamespace=0 AND \(Product /.test( p.where ) ? 'product' : 'park';
				const table = TABLES[ p.tables ];
				return jq( { cargoquery: Object.keys( pages ).filter( function ( t ) {
					if ( !new RegExp( '\\{\\{\\s*' + table + '\\s*[|}\\n]', 'i' ).test( pages[ t ].text ) ) { return false; }
					return column === 'park' ? named.has( parkOf( t ) ) :
						paramLinks( t, column ).some( function ( l ) { return named.has( l ); } );
				} ).map( function ( t ) { return { title: { page: t, status: statusOf( t ) } }; } ) } );
			}
			if ( p.list === 'categorymembers' ) {
				const cat = wt.titleKey( p.cmtitle );
				const ns = String( p.cmnamespace ).split( '|' ).map( Number );
				return jq( { query: { categorymembers: Object.keys( pages ).filter( function ( t ) {
					return ns.indexOf( pages[ t ].ns ) !== -1 && categoriesOf( t ).indexOf( cat ) !== -1;
				} ).map( function ( t ) { return { pageid: pages[ t ].id, ns: pages[ t ].ns, title: t }; } ) } } );
			}
			if ( p.list === 'backlinks' ) {
				const target = wt.titleKey( p.bltitle );
				const ns = p.blnamespace === undefined ? null : String( p.blnamespace ).split( '|' ).map( Number );
				return jq( { query: { backlinks: Object.keys( pages ).filter( function ( t ) {
					return t !== target && !redirectTarget( t ) && linksFrom( t ).has( target ) &&
						( !ns || ns.indexOf( pages[ t ].ns ) !== -1 );
				} ).map( function ( t ) { return { pageid: pages[ t ].id, ns: pages[ t ].ns, title: t }; } ) } } );
			}
			const asked = String( p.titles ).split( '|' );
			const redirects = [];
			const out = asked.map( function ( t ) {
				let title = wt.titleKey( t );
				if ( p.redirects && redirectTarget( title ) ) {
					redirects.push( { from: title, to: redirectTarget( title ) } );
					title = redirectTarget( title );
				}
				if ( !pages[ title ] ) { return { title: title, missing: true }; }
				const pg = { pageid: pages[ title ].id, title: title };
				if ( /categoryinfo/.test( p.prop || '' ) ) {
					const members = Object.keys( pages ).filter( function ( t ) {
						return pages[ t ].text.indexOf( '[[' + title + ']]' ) !== -1;
					} );
					pg.categoryinfo = { size: members.length, files: members.filter( function ( t ) { return pages[ t ].ns === 6; } ).length };
				}
				if ( /revisions/.test( p.prop || '' ) ) { pg.revisions = [ { slots: { main: { content: pages[ title ].text } } } ]; }
				if ( /redirects/.test( p.prop || '' ) ) {
					pg.redirects = Object.keys( pages ).filter( function ( r ) { return redirectTarget( r ) === title; } )
						.map( function ( r ) { return { title: r }; } );
				}
				return pg;
			} );
			const q = { pages: out };
			if ( redirects.length ) { q.redirects = redirects; }
			return jq( { query: q } );
		};
		Api.prototype.postWithToken = function ( token, p ) {
			log.push( { post: p } );
			if ( p.action === 'move' ) {
				if ( opts.failMove === p.from ) { return jq( null, 'protectedpage', 'The page is move-protected.' ); }
				if ( pages[ p.to ] && redirectTarget( p.to ) !== p.from ) { return jq( null, 'articleexists' ); }
				pages[ p.to ] = pages[ p.from ];
				delete pages[ p.from ];
				put( p.from, '#REDIRECT [[' + ( nsOf( p.to ) === 14 ? ':' : '' ) + p.to + ']]' );
				say( '── MOVE ' + p.from + ' → ' + p.to + ' (redirect left)\n   ' + p.reason );
				return jq( { move: { from: p.from, to: p.to, redirectcreated: true } } );
			}
			return jq( {} );
		};
		Api.prototype.edit = function ( title, fn ) {
			if ( !pages[ title ] ) { return jq( null, 'missingtitle' ); }
			let params;
			try {
				params = fn( { content: pages[ title ].text } );
			} catch ( e ) {
				return jq( null, e );
			}
			if ( params && typeof params.then === 'function' ) {
				// The transform refused: mw.Api passes its reason on as the code.
				return { then: function ( ok, fail ) {
					return params.then( null, function ( e ) { return fail( e ); } );
				} };
			}
			log.push( { edit: title, params: params } );
			put( title, params.text );
			say( '── EDIT ' + title + '\n   ' + params.summary + '\n' + params.text );
			return jq( { result: 'Success' } );
		};
		Api.prototype.post = function ( p ) {
			log.push( { post: p } );
			if ( p.action === 'purge' ) {
				// Past opts.linkLimit, as on the wiki: purged, but no links update.
				if ( starved ) { linkBudget = opts.linkLimit; starved = false; }
				const out = p.titles.split( '|' ).map( function ( t ) {
					if ( !pages[ t ] ) { return { title: t, missing: true }; }
					const r = { ns: pages[ t ].ns, title: t, purged: true };
					if ( opts.linkLimit === undefined || linkBudget-- > 0 ) { r.linkupdate = true; } else { starved = true; }
					return r;
				} );
				say( '── PURGE (links update) ' + out.filter( function ( r ) { return r.linkupdate; } )
					.map( function ( r ) { return r.title; } ).join( ', ' ) );
				return jq( { purge: out } );
			}
			return jq( {} );
		};

		function Title( t ) { this.t = wt.titleKey( t ); }
		Title.newFromText = function ( t ) {
			return /[#<>[\]|{}]/.test( t ) || !String( t ).trim() ? null : new Title( t );
		};
		Title.prototype.getNamespaceId = function () { return nsOf( this.t ); };
		Title.prototype.getPrefixedText = function () { return this.t; };

		const mw = {
			Api: Api,
			Title: Title,
			config: { get: function () { return null; } },
			util: { getUrl: function ( t, q ) {
				return 'https://coasterpedia.net/wiki/' + encodeURIComponent( t.replace( / /g, '_' ) ) +
					( q ? '?' + Object.keys( q ).map( function ( k ) { return k + '=' + q[ k ]; } ).join( '&' ) : '' );
			} }
		};

		return { mw: mw, pages: pages, log: log };
	}

	makeFakeWiki.SLIDES = SLIDES;
	makeFakeWiki.PARK = PARK;
	makeFakeWiki.OLD_PARK = OLD_PARK;
	makeFakeWiki.fileName = function ( title ) { return title.replace( / /g, '_' ) + '.wikitext'; };

	if ( typeof module !== 'undefined' && module.exports ) {
		module.exports = makeFakeWiki;
	} else {
		root.makeFakeWiki = makeFakeWiki;
	}
}( this ) );
