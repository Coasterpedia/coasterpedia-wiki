/**
 * image-wizard-wikitext.js
 *
 * Surgical reads and writes of an existing File page's wikitext, for the
 * file-page editor (image-doc-editor.vue). Pure string work — no network, no
 * DOM — so the harness can prove it.
 *
 * The publish path never needs this: it BUILDS a page from nothing and every
 * param is its own. Editing is the opposite problem — a page that has been round
 * the houses holds far more than the wizard would have written, and almost none
 * of it is ours to touch. So nothing here reformats, normalises or re-emits: an
 * edit splices the one value it was asked to change and leaves every byte either
 * side, including whitespace habits and param name case.
 *
 * The two things that get edited live in different places, hence two halves:
 *   • named params inside {{Image documentation}} (attraction, park, type, …);
 *   • [[Category:…]] membership links, which sit in the page body outside it.
 */

/**
 * The names the File-namespace documentation template answers to.
 *
 * {{Information}} is a redirect the wizard emitted for a period, and thousands
 * of pages still carry it with the same param structure. Both are edited where
 * they stand rather than normalised — a rename would put a second, unrelated
 * change in every diff.
 */
const DOC_TEMPLATES = [ 'Image documentation', 'Information' ];

/**
 * Param order as buildFilePageText emits it, used to place a param the page
 * does not have yet. A backfilled `attraction=` lands where the wizard would
 * have put it rather than tacked on the end, so a page that has been through
 * both routes reads the same.
 *
 * A name absent from this list sorts last — it is something the wizard does not
 * write and we have no opinion about.
 */
const PARAM_ORDER = [
	'description', 'attraction', 'park', 'operator', 'subject', 'type',
	'date', 'source', 'url', 'author', 'license', 'latitude', 'longitude', 'heading'
];

/**
 * Normalise a template or param name for comparison: MediaWiki treats
 * underscores as spaces and is case-insensitive on the first letter, and
 * {{Image documentation}} deliberately reads both `attraction` and
 * `Attraction`. Lowercasing the lot covers all of it.
 *
 * @param {string} name
 * @return {string}
 */
function normaliseName( name ) {
	return String( name == null ? '' : name )
		.replace( /_/g, ' ' )
		.replace( /^\s*(?::\s*)?(?:template\s*:\s*)?/i, '' )
		.replace( /\s+/g, ' ' )
		.trim()
		.toLowerCase();
}

/**
 * If an opaque construct starts at `i`, the index just past it.
 *
 * Comments and <nowiki> are where a brace or pipe is literal text rather than
 * syntax. Stepping over them wholesale stops a commented-out `|park=` being
 * mistaken for a real param.
 *
 * @param {string} text
 * @param {number} i
 * @return {number} index past the construct, or -1 if none starts here
 */
function opaqueEnd( text, i ) {
	if ( text.charAt( i ) !== '<' ) {
		return -1;
	}
	if ( text.substr( i, 4 ) === '<!--' ) {
		const end = text.indexOf( '-->', i + 4 );
		return end === -1 ? text.length : end + 3;
	}
	if ( /^<nowiki\s*>/i.test( text.substr( i, 16 ) ) ) {
		const close = /<\/nowiki\s*>/i.exec( text.slice( i ) );
		return close ? i + close.index + close[ 0 ].length : text.length;
	}
	return -1;
}

/**
 * Read the template call opening at `start`, returning its extent and the
 * positions of its TOP-LEVEL pipes — the ones that separate its own params,
 * as opposed to pipes belonging to a nested template or a piped wikilink.
 *
 * Both are common in the description param alone, where splitting on every pipe
 * would tear a piped wikilink in half.
 *
 * @param {string} text
 * @param {number} start index of the opening '{{'
 * @return {Object|null} { start, end, pipes } — end is just past the '}}'
 */
function readTemplate( text, start ) {
	let i = start + 2;
	let depth = 1;
	let link = 0;
	const pipes = [];
	while ( i < text.length ) {
		const jump = opaqueEnd( text, i );
		if ( jump !== -1 ) {
			i = jump;
			continue;
		}
		const two = text.substr( i, 2 );
		if ( two === '{{' ) {
			depth++;
			i += 2;
			continue;
		}
		if ( two === '}}' ) {
			depth--;
			i += 2;
			if ( depth === 0 ) {
				return { start: start, end: i, pipes: pipes };
			}
			continue;
		}
		if ( two === '[[' ) {
			link++;
			i += 2;
			continue;
		}
		if ( two === ']]' ) {
			if ( link > 0 ) {
				link--;
			}
			i += 2;
			continue;
		}
		if ( text.charAt( i ) === '|' && depth === 1 && link === 0 ) {
			pipes.push( i );
		}
		i++;
	}
	// Unclosed. Refusing to guess where it ended is the point: every write here
	// is a splice by index, and a wrong end index would corrupt the page.
	return null;
}

/**
 * Locate the documentation template in a page.
 *
 * Descends into templates that don't match rather than skipping them whole,
 * because the wizard's own output has been seen wrapped in a language template
 * ({{en|1={{Image documentation|…}}}}) on Commons-imported pages — the same
 * wrapper the backfill tool learned to unwrap.
 *
 * @param {string} text
 * @param {string[]} [aliases] defaults to DOC_TEMPLATES
 * @return {Object|null} { start, end, pipes, name }
 */
function findTemplate( text, aliases ) {
	const want = ( aliases || DOC_TEMPLATES ).map( normaliseName );
	const src = String( text == null ? '' : text );
	let i = 0;
	while ( i < src.length ) {
		const jump = opaqueEnd( src, i );
		if ( jump !== -1 ) {
			i = jump;
			continue;
		}
		if ( src.substr( i, 2 ) === '{{' ) {
			const tpl = readTemplate( src, i );
			if ( tpl ) {
				const nameEnd = tpl.pipes.length ? tpl.pipes[ 0 ] : tpl.end - 2;
				// Comments are stripped from a template name by the parser before
				// it resolves — and a page really does carry them there, since
				// commenting a param out leaves the comment sitting between the
				// name and the first surviving pipe.
				const name = normaliseName(
					src.slice( i + 2, nameEnd ).replace( /<!--[\s\S]*?-->/g, '' )
				);
				if ( want.indexOf( name ) !== -1 ) {
					tpl.name = name;
					return tpl;
				}
			}
			i += 2;
			continue;
		}
		i++;
	}
	return null;
}

/**
 * The first '=' that separates a param's name from its value — top level only,
 * so an '=' inside a nested template or a link (a URL query string in a source
 * param, say) doesn't split the param in the wrong place.
 *
 * @param {string} text
 * @param {number} from
 * @param {number} to
 * @return {number} index of the '=', or -1 for a positional param
 */
function topLevelEq( text, from, to ) {
	let i = from;
	let depth = 0;
	let link = 0;
	while ( i < to ) {
		const jump = opaqueEnd( text, i );
		if ( jump !== -1 ) {
			i = Math.min( jump, to );
			continue;
		}
		const two = text.substr( i, 2 );
		if ( two === '{{' ) {
			depth++;
			i += 2;
			continue;
		}
		if ( two === '}}' ) {
			if ( depth > 0 ) {
				depth--;
			}
			i += 2;
			continue;
		}
		if ( two === '[[' ) {
			link++;
			i += 2;
			continue;
		}
		if ( two === ']]' ) {
			if ( link > 0 ) {
				link--;
			}
			i += 2;
			continue;
		}
		if ( text.charAt( i ) === '=' && depth === 0 && link === 0 ) {
			return i;
		}
		i++;
	}
	return -1;
}

/**
 * The template's params as spans into `text`.
 *
 * Each carries the offsets an edit needs: `pipe`..`to` is the whole segment
 * (what a removal deletes) and `valueFrom`..`valueTo` is the raw value
 * including its surrounding whitespace (what a replacement writes inside).
 *
 * @param {string} text
 * @param {Object} tpl from findTemplate
 * @return {Object[]}
 */
function paramSpans( text, tpl ) {
	const out = [];
	for ( let k = 0; k < tpl.pipes.length; k++ ) {
		const from = tpl.pipes[ k ] + 1;
		const to = k + 1 < tpl.pipes.length ? tpl.pipes[ k + 1 ] : tpl.end - 2;
		const eq = topLevelEq( text, from, to );
		if ( eq === -1 ) {
			out.push( { pipe: tpl.pipes[ k ], from: from, to: to, name: null } );
			continue;
		}
		out.push( {
			pipe: tpl.pipes[ k ],
			from: from,
			to: to,
			name: text.slice( from, eq ).trim(),
			key: normaliseName( text.slice( from, eq ) ),
			valueFrom: eq + 1,
			valueTo: to,
			value: text.slice( eq + 1, to )
		} );
	}
	return out;
}

/**
 * Every named param of the page's documentation template, keyed by its
 * lowercased name with the value trimmed — the shape the editor seeds from.
 *
 * @param {string} text
 * @return {Object|null} null when the page has no documentation template
 */
function readParams( text ) {
	const src = String( text == null ? '' : text );
	const tpl = findTemplate( src );
	if ( !tpl ) {
		return null;
	}
	const params = {};
	paramSpans( src, tpl ).forEach( function ( span ) {
		if ( span.key && params[ span.key ] === undefined ) {
			params[ span.key ] = span.value.trim();
		}
	} );
	return params;
}

/**
 * Where a param not currently present should be inserted, and how it should be
 * punctuated.
 *
 * @param {string} text
 * @param {Object} tpl
 * @param {Object[]} spans
 * @param {string} key
 * @return {Object} { at, multiline }
 */
function insertionPoint( text, tpl, spans, key ) {
	// A multi-line call gets one param per line, a one-liner stays a one-liner.
	// Matching what the page already does keeps the diff to the inserted line.
	const multiline = /\n\s*\|/.test( text.slice( tpl.start, tpl.end ) );
	const rank = PARAM_ORDER.indexOf( key );
	const mine = rank === -1 ? PARAM_ORDER.length : rank;
	for ( let i = 0; i < spans.length; i++ ) {
		const span = spans[ i ];
		if ( !span.key ) {
			continue;
		}
		const theirs = PARAM_ORDER.indexOf( span.key );
		if ( theirs !== -1 && theirs > mine ) {
			return { at: span.pipe, multiline: multiline };
		}
	}
	return { at: tpl.end - 2, multiline: multiline };
}

/**
 * Set, change or remove named params of the page's documentation template.
 *
 * `patch` maps param name to its new value; null or '' REMOVES the param
 * (rather than leaving an empty one behind), which is what clearing a park on a
 * travelling ride has to do — the template's #if and Cargo both treat empty and
 * absent alike, so an empty param is only litter. A param that is already
 * absent and asked to be empty is a no-op.
 *
 * Existing params keep the name-case the page wrote them in and the whitespace
 * around their value: `| park = Alton Towers\n` stays spaced that way with only
 * the name between the spaces replaced.
 *
 * @param {string} text
 * @param {Object} patch
 * @return {string|null} the new wikitext, or null if there is no template to edit
 */
function writeParams( text, patch ) {
	const src = String( text == null ? '' : text );
	const tpl = findTemplate( src );
	if ( !tpl ) {
		return null;
	}
	const spans = paramSpans( src, tpl );

	// Every edit is expressed as a splice into the ORIGINAL string, then applied
	// back-to-front so that earlier offsets stay valid — the alternative,
	// rewriting as we go, invalidates every span the moment the first one lands.
	const edits = [];
	Object.keys( patch ).forEach( function ( name ) {
		const key = normaliseName( name );
		const raw = patch[ name ];
		const value = raw == null ? '' : String( raw ).trim();
		const span = spans.find( function ( s ) {
			return s.key === key;
		} );

		if ( span && !value ) {
			edits.push( { from: span.pipe, to: span.to, text: '' } );
			return;
		}
		if ( span ) {
			// Preserve the value's own padding — a page written `| park = X`
			// should not silently become `| park =X`.
			const lead = /^[ \t]*/.exec( span.value )[ 0 ];
			const trail = /\s*$/.exec( span.value )[ 0 ];
			edits.push( { from: span.valueFrom, to: span.valueTo, text: lead + value + trail } );
			return;
		}
		if ( !value ) {
			return;
		}
		const point = insertionPoint( src, tpl, spans, key );
		const rank = PARAM_ORDER.indexOf( key );
		edits.push( {
			from: point.at,
			to: point.at,
			rank: rank === -1 ? PARAM_ORDER.length : rank,
			text: '|' + key + '=' + value + ( point.multiline ? '\n' : '' )
		} );
	} );

	// Back-to-front, so an earlier edit's offsets stay valid. Two ties break at
	// one offset, in this order:
	//
	//  * a REMOVAL and an INSERTION can share a `from`, because insertionPoint
	//    aims at the pipe of the first later-ranked param — possibly the very
	//    param being removed. Ordering by `to` descending applies the removal
	//    first; the other way round its range eats the freshly inserted text.
	//  * several new params commonly share one insertion point, and inserting at
	//    the same offset REVERSES them, so the last-wanted goes first.
	edits.sort( function ( a, b ) {
		return b.from - a.from || b.to - a.to || ( b.rank || 0 ) - ( a.rank || 0 );
	} );
	let out = src;
	edits.forEach( function ( edit ) {
		out = out.slice( 0, edit.from ) + edit.text + out.slice( edit.to );
	} );
	return out;
}

/**
 * The page's category MEMBERSHIP links, in document order.
 *
 * Only at template depth 0: a `[[Category:…]]` produced from inside a template
 * call is that template's business, and splicing it out of the call would
 * corrupt the param it sits in. `[[:Category:X]]` — a link TO a category — is
 * deliberately not matched; it is prose, not membership.
 *
 * @param {string} text
 * @return {Object[]} { from, to, name, sortKey, raw }
 */
function readCategories( text ) {
	const src = String( text == null ? '' : text );
	const out = [];
	let i = 0;
	let depth = 0;
	while ( i < src.length ) {
		const jump = opaqueEnd( src, i );
		if ( jump !== -1 ) {
			i = jump;
			continue;
		}
		const two = src.substr( i, 2 );
		if ( two === '{{' ) {
			depth++;
			i += 2;
			continue;
		}
		if ( two === '}}' ) {
			if ( depth > 0 ) {
				depth--;
			}
			i += 2;
			continue;
		}
		if ( two === '[[' ) {
			const close = src.indexOf( ']]', i + 2 );
			if ( close === -1 ) {
				i += 2;
				continue;
			}
			if ( depth === 0 ) {
				const m = /^\s*category\s*:\s*([^|]*?)\s*(?:\|([\s\S]*))?$/i
					.exec( src.slice( i + 2, close ) );
				if ( m && m[ 1 ] ) {
					out.push( {
						from: i,
						to: close + 2,
						name: m[ 1 ].replace( /_/g, ' ' ).trim(),
						sortKey: m[ 2 ] == null ? null : m[ 2 ],
						raw: src.slice( i, close + 2 )
					} );
				}
			}
			i = close + 2;
			continue;
		}
		i++;
	}
	return out;
}

/**
 * Rewrite the page's category membership to exactly `names`.
 *
 * A category the page already had keeps its ORIGINAL link verbatim, which is
 * how a sort key survives — `[[Category:Alton Towers| ]]` sorts that page first
 * in its category, and re-emitting it as a bare link would quietly move it.
 * New categories are appended as plain links at the foot of the page, where the
 * wizard puts them.
 *
 * Unchanged input returns the text untouched, so opening the editor and saving
 * without touching categories produces no category churn in the diff.
 *
 * @param {string} text
 * @param {string[]} names bare category names, no "Category:" prefix
 * @return {string}
 */
function writeCategories( text, names ) {
	const src = String( text == null ? '' : text );
	const existing = readCategories( src );
	const want = ( names || [] )
		.map( function ( n ) {
			return String( n == null ? '' : n ).replace( /^\s*category\s*:\s*/i, '' ).replace( /_/g, ' ' ).trim();
		} )
		.filter( Boolean )
		.filter( function ( n, i, all ) {
			return all.indexOf( n ) === i;
		} );

	const had = existing.map( function ( c ) {
		return c.name;
	} );
	if ( had.length === want.length && had.every( function ( n, i ) {
		return n === want[ i ];
	} ) ) {
		return src;
	}

	const byName = {};
	existing.forEach( function ( c ) {
		if ( byName[ c.name ] === undefined ) {
			byName[ c.name ] = c.raw;
		}
	} );

	// Cut every existing link out first, then re-lay the wanted set at the foot.
	// Rebuilding in place would have to decide what to do when the count changes;
	// cut-then-append has one answer for every case.
	let out = src;
	existing
		.slice()
		.sort( function ( a, b ) {
			return b.from - a.from;
		} )
		.forEach( function ( c ) {
			// A link that has a line to itself takes the line with it. Cutting
			// only the link would leave a blank line behind at every position it
			// was removed from, which is churn this edit invented rather than
			// anything the user asked for.
			let from = c.from;
			let to = c.to;
			const lineStart = out.lastIndexOf( '\n', from - 1 ) + 1;
			const alone = /^[ \t]*$/.test( out.slice( lineStart, from ) );
			const after = /^[ \t]*\n/.exec( out.slice( to ) );
			if ( alone && after ) {
				from = lineStart;
				to += after[ 0 ].length;
			}
			out = out.slice( 0, from ) + out.slice( to );
		} );

	out = out
		.replace( /[ \t]+$/gm, '' )
		.replace( /\n{3,}/g, '\n\n' )
		.replace( /\s+$/, '' );

	const block = want.map( function ( name ) {
		return byName[ name ] || '[[Category:' + name + ']]';
	} );
	return block.length ? out + '\n' + block.join( '\n' ) : out;
}

/* ============================================================================
 * The {{en|1=…}} language wrapper
 *
 * UploadWizard wrapped every description it wrote in a language template, and
 * thousands of imported files still carry it. It is markup ABOUT the description
 * rather than part of it, so the editor hides it: unwrap for display, wrap again
 * on save. Preserved rather than dropped, because removing it is a separate
 * decision about thousands of pages.
 * ==========================================================================*/

// An ISO-ish language code — the shape {{en}}, {{de}}, {{pt-br}} share and that
// no other template on a file page has. Paired with the requirement that the
// wrapper be the WHOLE description, this is what stops {{own}} or {{Location}}
// being mistaken for one.
const LANGUAGE_CODE = /^[a-z]{2,3}(?:-[a-z0-9-]+)?$/;

/**
 * The text inside a language wrapper, or null if this isn't one.
 *
 * Requires the value to be exactly one template call with exactly one argument.
 * A description that merely CONTAINS an {{en|…}} — or one wrapper followed by
 * more prose — is left alone: unwrapping that would change what the page says.
 *
 * @param {string} value a description param's value
 * @return {Object|null} { lang, inner, numbered }
 */
function unwrapLanguage( value ) {
	const src = String( value == null ? '' : value ).trim();
	if ( src.slice( 0, 2 ) !== '{{' ) {
		return null;
	}
	const tpl = readTemplate( src, 0 );
	// Anything after the closing braces means the wrapper is not the whole value.
	if ( !tpl || tpl.end !== src.length ) {
		return null;
	}
	const nameEnd = tpl.pipes.length ? tpl.pipes[ 0 ] : tpl.end - 2;
	const lang = normaliseName( src.slice( 2, nameEnd ).replace( /<!--[\s\S]*?-->/g, '' ) );
	if ( !LANGUAGE_CODE.test( lang ) ) {
		return null;
	}
	const spans = paramSpans( src, tpl );
	if ( spans.length !== 1 ) {
		return null;
	}
	const span = spans[ 0 ];
	const numbered = span.key === '1';
	return {
		lang: lang,
		numbered: numbered,
		inner: numbered ? span.value : src.slice( span.from, span.to )
	};
}

/**
 * Put a description back inside its wrapper.
 *
 * Uses the numbered form whenever the text contains an '=' — a bare positional
 * argument would be read as `name=value` and silently lose everything before
 * the first equals sign. That is why UploadWizard wrote `1=` in the first place.
 *
 * @param {Object} wrapper from unwrapLanguage
 * @param {string} inner
 * @return {string}
 */
function wrapLanguage( wrapper, inner ) {
	const text = String( inner == null ? '' : inner );
	const numbered = wrapper.numbered || text.indexOf( '=' ) !== -1;
	return '{{' + wrapper.lang + '|' + ( numbered ? '1=' : '' ) + text + '}}';
}

/**
 * The templates that carry a file's position.
 *
 * All three are the same thing, but a page names whichever it was written with.
 * This is a SEPARATE template from {{Image documentation}}, which is why reading
 * that template's latitude/longitude params is not enough — an imported file
 * typically has no such params and a {{Location}} instead.
 */
const COORD_TEMPLATES = [ 'Location', 'Location dec', 'Coord' ];

const HEMISPHERE = /^[NSEW]$/i;
const NUMBER = /^[+-]?\d+(?:\.\d+)?$/;

/**
 * One coordinate from a degrees/minutes/seconds group.
 *
 * @param {number} deg
 * @param {number} min
 * @param {number} sec
 * @param {string} hemisphere
 * @return {number}
 */
function fromDms( deg, min, sec, hemisphere ) {
	const value = Math.abs( deg ) + ( min || 0 ) / 60 + ( sec || 0 ) / 3600;
	return /^[SW]$/i.test( hemisphere ) || deg < 0 ? -value : value;
}

/**
 * Decimal lat/lon from {{Coord}}'s positional arguments.
 *
 * The template accepts four arities — decimal (`lat|lon`), and degrees with
 * optional minutes and seconds, each followed by a hemisphere letter. Trailing
 * arguments that are neither a number nor a hemisphere end the coordinate:
 * `{{Coord|-27.9|153.3|type:landmark}}` is a real and common shape.
 *
 * @param {string[]} args
 * @return {Object|null} { lat, lon }
 */
function parseCoordArgs( args ) {
	const parts = [];
	for ( let i = 0; i < args.length; i++ ) {
		if ( !NUMBER.test( args[ i ] ) && !HEMISPHERE.test( args[ i ] ) ) { break; }
		parts.push( args[ i ] );
	}
	const n = parts.map( Number );
	const hemi = function ( i ) { return HEMISPHERE.test( parts[ i ] || '' ); };
	let out = null;
	if ( parts.length >= 8 && hemi( 3 ) && hemi( 7 ) ) {
		out = { lat: fromDms( n[ 0 ], n[ 1 ], n[ 2 ], parts[ 3 ] ), lon: fromDms( n[ 4 ], n[ 5 ], n[ 6 ], parts[ 7 ] ) };
	} else if ( parts.length >= 6 && hemi( 2 ) && hemi( 5 ) ) {
		out = { lat: fromDms( n[ 0 ], n[ 1 ], 0, parts[ 2 ] ), lon: fromDms( n[ 3 ], n[ 4 ], 0, parts[ 5 ] ) };
	} else if ( parts.length >= 4 && hemi( 1 ) && hemi( 3 ) ) {
		out = { lat: fromDms( n[ 0 ], 0, 0, parts[ 1 ] ), lon: fromDms( n[ 2 ], 0, 0, parts[ 3 ] ) };
	} else if ( parts.length >= 2 && !hemi( 0 ) && !hemi( 1 ) ) {
		out = { lat: n[ 0 ], lon: n[ 1 ] };
	}
	if ( !out || isNaN( out.lat ) || isNaN( out.lon ) ) { return null; }
	// A coordinate outside the globe is a parse that went wrong, not a place.
	if ( Math.abs( out.lat ) > 90 || Math.abs( out.lon ) > 180 ) { return null; }
	return out;
}

/**
 * The page's position, from whichever coordinate template carries it.
 *
 * @param {string} text
 * @return {Object|null} { lat, lon }
 */
function readCoordinates( text ) {
	const src = String( text == null ? '' : text );
	const tpl = findTemplate( src, COORD_TEMPLATES );
	if ( !tpl ) {
		return null;
	}
	const positional = paramSpans( src, tpl )
		.filter( function ( span ) { return !span.key; } )
		.map( function ( span ) { return src.slice( span.from, span.to ).trim(); } );
	return parseCoordArgs( positional );
}

module.exports = {
	DOC_TEMPLATES,
	COORD_TEMPLATES,
	PARAM_ORDER,
	readCoordinates,
	unwrapLanguage,
	wrapLanguage,
	normaliseName,
	findTemplate,
	readParams,
	writeParams,
	readCategories,
	writeCategories
};
