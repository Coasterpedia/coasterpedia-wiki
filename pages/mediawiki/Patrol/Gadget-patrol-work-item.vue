<template>
	<section class="pt-run" :aria-busy="loading ? 'true' : 'false'">
		<header class="pt-run__head">
			<h2 class="pt-run__title"><a :href="url( item.title )" target="_blank" rel="noopener">{{ item.title }}</a></h2>
			<p class="pt-run__meta">{{ headline }} <a :href="url( item.talk )" target="_blank" rel="noopener">Talk page</a></p>
		</header>

		<!-- The note, and what's been said about it since. -->
		<div class="pt-notes">
			<div class="pt-note">
				<span class="pt-note__head">
					<strong>{{ item.note.reviewing ? reviewingLabel : 'Needs work' }}</strong>
					<span v-for="r in item.note.reasons" :key="r" class="t-chip">{{ label( r ) }}</span>
				</span>
				<span v-if="item.note.note">
					<template v-for="( b, i ) in bits( item.note.note )" :key="i"><a v-if="b.href" :href="b.href" target="_blank" rel="noopener noreferrer nofollow">{{ b.text }}</a><template v-else>{{ b.text }}</template></template>
				</span>
				<span class="pt-hint">
					{{ item.note.by + ' · ' + date( item.noted ) + ( item.note.user ? ' · about ' + item.note.user + '\'s ' : '' ) }}<template v-if="item.note.user"><a v-if="revsUrl" :href="revsUrl" target="_blank" rel="noopener">{{ revsWord }}</a><template v-else>{{ revsWord }}</template></template>
				</span>
			</div>
			<div v-for="( c, n ) in comments" :key="c.time + n" class="pt-note">
				<span class="pt-hint"><strong>{{ c.user || 'Unsigned' }}</strong> · {{ date( c.time ) }}{{ c.heading ? ' · under “' + c.heading + '” on the talk page' : '' }}</span>
				<p v-for="( para, j ) in c.text.split( '\n' )" :key="j" class="pt-work__said">
					<template v-for="( b, i ) in bits( para )" :key="i"><a v-if="b.href" :href="b.href" target="_blank" rel="noopener noreferrer nofollow">{{ b.text }}</a><template v-else>{{ b.text }}</template></template>
				</p>
			</div>
		</div>

		<cdx-message v-if="loadError" type="error">{{ loadError }}</cdx-message>

		<div v-if="mode" class="pt-collapsed">
			<span>{{ collapsedLine }}</span>
			<cdx-button weight="quiet" @click="mode = ''">Show the change</cdx-button>
		</div>
		<template v-else>
			<cdx-message v-if="item.gone" type="warning">This article has been deleted or moved away from its talk page. If nothing replaced it, mark the note done.</cdx-message>
			<cdx-message v-else-if="item.redirect" type="warning">This article is now a redirect, so the note may not apply any more.</cdx-message>

			<div v-if="change && change.added.length" class="pt-links">
				<span class="pt-label">Links added</span>
				<ul class="pt-list">
					<li v-for="l in change.added" :key="l.url" class="pt-links__row">
						<a :href="l.url" target="_blank" rel="noopener noreferrer nofollow"><strong>{{ l.host }}</strong>{{ pathOf( l ) }}</a>
						<span v-if="l.archive" class="pt-hint">archived copy</span>
					</li>
				</ul>
			</div>

			<div v-if="!item.gone && change" class="pt-row">
				<div v-if="change.diff" class="t-segmented" role="group" aria-label="Show the article as">
					<button type="button" class="t-segmented__option" :aria-pressed="view === 'changes' ? 'true' : 'false'" @click="setView( 'changes' )">Changes</button>
					<button type="button" class="t-segmented__option" :aria-pressed="view === 'page' ? 'true' : 'false'" @click="setView( 'page' )">Page</button>
				</div>
				<span class="pt-hint">{{ sinceLine + ( allUrl ? ' · ' : '' ) }}<template v-if="allUrl"><a :href="allUrl" target="_blank" rel="noopener">{{ allWords }}</a></template></span>
			</div>

			<p v-if="!item.gone && loading" class="pt-hint pt-pad">Loading the article…</p>
			<div v-else-if="change && view === 'changes' && change.diff" class="pt-diff">
				<table class="diff">
					<colgroup>
						<col class="diff-marker">
						<col class="diff-content">
						<col class="diff-marker">
						<col class="diff-content">
					</colgroup>
					<tbody v-html="change.diff"></tbody>
				</table>
			</div>
			<div v-else-if="change && change.to" class="pt-preview__body" @click="onPreviewClick">
				<p v-if="!pageHtml" class="pt-hint">{{ pageError || 'Rendering the page…' }}</p>
				<div v-else v-html="pageHtml"></div>
			</div>
		</template>

		<!-- ── What the patroller does about it ───────────────────────── -->
		<div v-if="mode === 'edit'" class="pt-panel">
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">What needs work?</legend>
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
						@click="toggleReason( r.key )"
					>{{ r.label }}</button>
				</div>
			</fieldset>
			<cdx-field class="pt-field">
				<template #label>Note</template>
				<cdx-text-area v-model="noteText" :rows="2" placeholder="What needs doing, in a sentence"></cdx-text-area>
			</cdx-field>
		</div>
		<div v-else-if="mode" class="pt-panel">
			<cdx-field class="pt-field">
				<template #label>{{ replyLabel }}</template>
				<template #help-text>{{ replyHelp }}</template>
				<cdx-text-area v-model="words" :rows="3"></cdx-text-area>
			</cdx-field>
		</div>

		<cdx-message v-if="error" type="error">{{ error }}</cdx-message>

		<div class="pt-actions">
			<template v-if="!mode">
				<cdx-button action="progressive" weight="primary" :disabled="busy" @click="askDone">{{ busy ? 'Saving…' : talks ? 'Mark done…' : 'Mark done' }} <kbd>D</kbd></cdx-button>
				<cdx-button :disabled="busy" @click="open( 'reply' )">{{ item.note.reviewing ? 'Not yet…' : 'Reply…' }} <kbd>R</kbd></cdx-button>
				<cdx-button :disabled="busy" @click="open( 'edit' )">Edit note… <kbd>N</kbd></cdx-button>
				<cdx-button v-if="!item.gone" weight="quiet" :disabled="busy" @click="openEditor">Edit article ↗</cdx-button>
				<span class="pt-actions__spacer"></span>
				<cdx-button weight="quiet" :disabled="busy" @click="$emit( 'skip' )">Skip <kbd>J</kbd></cdx-button>
			</template>
			<template v-else>
				<cdx-button action="progressive" weight="primary" :disabled="busy || !canSubmit" @click="submit">{{ submitLabel }}</cdx-button>
				<cdx-button :disabled="busy" @click="mode = ''">Cancel <kbd>Esc</kbd></cdx-button>
			</template>
		</div>
	</section>
</template>

<script>
// One Needs work note: what was asked for, what's been said since, and how the
// article has changed since a patroller last dealt with it. Marking it done,
// sending it back or replying all happen here, on the note's talk page.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextArea } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );

module.exports = exports = defineComponent( {
	name: 'PatrolWorkItem',
	components: { CdxButton, CdxMessage, CdxField, CdxTextArea },
	props: {
		// From api.fetchWork().
		item: { type: Object, required: true }
	},
	emits: [ 'done', 'replied', 'skip' ],
	data: function () {
		return {
			REASONS: core.VOCAB.reasons,
			change: null, loading: true, loadError: '',
			view: 'changes', pageHtml: '', pageError: '',
			mode: '', words: '', noteText: '', reasons: [],
			busy: false, error: ''
		};
	},
	computed: {
		state: function () { return core.workState( this.item ); },
		reviewingLabel: function () { return core.VOCAB.reviewing || 'Being reviewed'; },
		comments: function () { return this.item.thread.concat( this.item.elsewhere ); },
		headline: function () {
			const it = this.item;
			if ( this.state === 'check' ) {
				return ( it.note.fixedby || 'An editor' ) + ' said this was fixed on ' + core.longDate( core.workTime( it ) ) + '.';
			}
			const parts = [];
			if ( it.reply ) {
				parts.push( it.reply.user + ' replied on ' + core.longDate( it.reply.time ) );
			}
			if ( it.edit ) {
				parts.push( it.edit.user + ' edited the article on ' + core.longDate( it.edit.timestamp ) );
			}
			return parts.length ? parts.join( ', and ' ) + '.' : 'Nobody has replied or edited it since the note, apart from patrollers and bots.';
		},
		// Who a reply is to: whoever claimed it, wrote last or edited last.
		person: function () {
			const it = this.item;
			return it.note.reviewing ? it.note.fixedby : it.reply ? it.reply.user : it.edit ? it.edit.user : '';
		},
		// Only people who've written under the note follow it. Anyone else hears
		// about a reply through a mention at its start.
		mention: function () {
			const who = this.person;
			return who && !this.item.thread.some( function ( c ) { return c.user === who; } ) ? '@[[User:' + who + '|' + who + ']] ' : '';
		},
		// Whether marking it done should offer a reply first. Someone who only
		// edited may not have been answering the note.
		talks: function () { return this.item.note.reviewing || !!this.item.reply; },
		revsWord: function () { return /^0-/.test( this.item.note.revs ) ? 'page' : 'edits'; },
		revsUrl: function () {
			const m = /^(\d+)-(\d+)$/.exec( this.item.note.revs );
			return !m ? '' : mw.util.getUrl( m[ 1 ] === '0' ? 'Special:PermanentLink/' + m[ 2 ] : 'Special:Diff/' + m[ 1 ] + '/' + m[ 2 ] );
		},
		sinceLine: function () {
			const answered = Date.parse( this.item.base ) > Date.parse( this.item.noted );
			const when = ( answered ? 'a patroller\'s reply on ' : 'the note on ' ) + core.longDate( this.item.base );
			return ( this.change.diff ? 'Changes since ' : 'The article hasn\'t changed since ' ) + when;
		},
		// Once a patroller has replied, the changes start from there, so the
		// earlier ones are a link away.
		allUrl: function () {
			const m = /-(\d+)$/.exec( this.item.note.revs );
			return m && this.change.to && Number( m[ 1 ] ) < this.change.from ? mw.util.getUrl( 'Special:Diff/' + m[ 1 ] + '/' + this.change.to ) : '';
		},
		allWords: function () { return 'everything since ' + ( this.item.note.user ? this.item.note.user + '\'s ' + this.revsWord : 'the edits noted' ); },
		collapsedLine: function () {
			return this.item.gone ? 'The article has gone' : this.change ? this.sinceLine : 'The change';
		},
		replyLabel: function () {
			return this.mode === 'reply' && this.item.note.reviewing ? 'What\'s still needed?' :
				this.person ? 'Reply to ' + this.person : 'Reply under the note';
		},
		replyHelp: function () {
			const where = 'Posted under the note on ' + this.item.talk + ', signed with your name' + ( !this.person ? '' : this.mention ? '. It starts with a mention of ' + this.person + ', which notifies them' : ', and it notifies ' + this.person ) + '. ';
			if ( this.mode === 'done' ) {
				return where + 'Leave it empty to mark done without a reply.';
			}
			return where + ( this.item.note.reviewing ?
				'“Not fixed yet.” goes in front of it, and the note goes back to waiting for an editor.' :
				'The note stays open and goes back to waiting for an editor.' );
		},
		canSubmit: function () {
			return this.mode === 'edit' ? this.reasons.length > 0 : this.mode === 'done' || this.item.note.reviewing || !!this.words.trim();
		},
		submitLabel: function () {
			if ( this.busy ) {
				return 'Saving…';
			}
			return this.mode === 'edit' ? 'Save note' :
				this.mode === 'done' ? ( this.words.trim() ? 'Mark done and reply' : 'Mark done' ) :
				this.item.note.reviewing ? 'Send back' : 'Reply';
		}
	},
	mounted: function () {
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
		this.load();
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
	},
	methods: {
		url: function ( t ) { return mw.util.getUrl( t ); },
		date: core.longDate,
		label: core.reasonLabel,
		pathOf: function ( l ) { return l.url.replace( /^https?:\/\/[^/]+/, '' ); },
		bits: function ( v ) {
			return core.textBits( v ).map( function ( b ) {
				return { text: b.text, href: b.url || ( b.page ? mw.util.getUrl( b.page ) : '' ) };
			} );
		},
		load: function () {
			const self = this;
			if ( this.item.gone ) {
				this.loading = false;
				return;
			}
			api.workChange( this.item ).then( function ( c ) {
				self.change = c;
				// With no change to show, the page itself is what there is to check.
				if ( !c.diff ) {
					self.setView( 'page' );
				}
			}, function ( e ) {
				self.loadError = 'Couldn\'t load the article: ' + e.message;
			} ).then( function () {
				self.loading = false;
			} );
		},
		setView: function ( v ) {
			const self = this;
			this.view = v;
			if ( v !== 'page' || this.pageHtml || !this.change.to ) {
				return;
			}
			this.pageError = '';
			api.previewHtml( this.change.to ).then( function ( html ) {
				self.pageHtml = html;
			}, function ( e ) {
				self.pageError = 'Couldn\'t render the page: ' + e.message;
			} );
		},
		// Links in a rendered page open in a new tab, so the list isn't lost.
		onPreviewClick: function ( e ) {
			const a = e.target && e.target.closest ? e.target.closest( 'a' ) : null;
			const href = a ? a.getAttribute( 'href' ) || '' : '';
			if ( !href || href.charAt( 0 ) === '#' ) {
				return;
			}
			e.preventDefault();
			window.open( a.href, '_blank', 'noopener' );
		},
		openEditor: function () {
			window.open( mw.util.getUrl( this.item.title, { action: 'edit' } ), '_blank', 'noopener' );
		},
		open: function ( mode ) {
			this.error = '';
			this.mode = mode;
			this.words = mode === 'done' ? 'Done, thanks.' : '';
			if ( mode === 'edit' ) {
				this.reasons = this.item.note.reasons.slice();
				this.noteText = this.item.note.note.replace( /\{\{!\}\}/g, '|' );
			}
		},
		// The reply is what the editor hears, so the patroller sees it before it goes.
		askDone: function () {
			if ( this.talks ) {
				this.open( 'done' );
			} else {
				this.save( 'done' );
			}
		},
		toggleReason: function ( k ) {
			const i = this.reasons.indexOf( k );
			if ( i === -1 ) {
				this.reasons.push( k );
			} else {
				this.reasons.splice( i, 1 );
			}
		},
		submit: function () { this.save( this.mode ); },
		save: function ( what ) {
			const self = this;
			const it = this.item;
			const words = this.words.trim() && this.mention + this.words.trim();
			const note = this.noteText.trim();
			const reasons = this.reasons.slice();
			this.busy = true;
			this.error = '';
			( what === 'edit' ? api.updateNote( it.talk, it.note, reasons, note ) :
				what === 'done' ? api.markDone( it.talk, it.note, this.mode === 'done' ? words : '' ) :
				it.note.reviewing ? api.notYet( it.talk, it.note, words ) :
				api.replyNote( it.talk, it.note, words )
			).then( function () {
				self.mode = '';
				if ( what === 'edit' ) {
					it.note.reasons = reasons;
					it.note.note = note;
				} else if ( what === 'done' ) {
					self.$emit( 'done', it.key, 'Marked ' + it.title + ' done' );
				} else {
					self.$emit( 'replied', it.key, {
						user: api.me(), time: new Date().toISOString(),
						text: it.note.reviewing ? ( 'Not fixed yet. ' + words ).trim() : words
					}, it.note.reviewing ? 'Sent ' + it.title + ' back' : 'Replied about ' + it.title );
				}
			}, function ( e ) {
				self.error = ( e && e.message ) || 'Something went wrong.';
			} ).then( function () {
				self.busy = false;
			} );
		},
		key: function ( e ) {
			const el = e.target;
			const k = e.key.toLowerCase();
			if ( e.metaKey || e.ctrlKey || e.altKey || this.busy ) {
				return;
			}
			if ( k === 'escape' && this.mode ) {
				this.mode = '';
				e.preventDefault();
				return;
			}
			if ( this.mode || ( el && ( /^(INPUT|TEXTAREA|SELECT)$/.test( el.tagName || '' ) || el.isContentEditable ) ) ) {
				return;
			}
			if ( k === 'd' ) {
				this.askDone();
			} else if ( k === 'r' ) {
				this.open( 'reply' );
			} else if ( k === 'n' ) {
				this.open( 'edit' );
			} else {
				return;
			}
			e.preventDefault();
		}
	}
} );
</script>
