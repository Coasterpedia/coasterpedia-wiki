<template>
	<div v-if="canThank || showWelcome || welcome === 'done'" class="pt-greet">
		<template v-if="canThank">
			<span v-if="thanks === 'done'" class="pt-done">Thanked</span>
			<cdx-button v-else :disabled="thanks === 'busy'" @click="sendThanks">{{ thanks === 'busy' ? 'Thanking…' : 'Thank' }}</cdx-button>
		</template>
		<span v-if="welcome === 'done'" class="pt-done">{{ already ? 'Already welcomed' : 'Welcomed' }} on <a :href="talkUrl" target="_blank" rel="noopener">their talk page</a></span>
		<cdx-button v-else-if="showWelcome" :disabled="welcome === 'busy'" @click="sendWelcome">{{ welcome === 'busy' ? 'Posting…' : 'Post welcome message' }}</cdx-button>
		<span v-if="error" class="pt-greet__error" role="alert">{{ error }}</span>
	</div>
</template>

<script>
// Two things to do for the person rather than the edit: thank them for it
// (Extension:Thanks), and post Template:User welcome message to a new user's
// talk page. Neither patrols anything, so the run or file stays open. Both
// send at once and can't be taken back, so neither has a keyboard shortcut.
const { defineComponent } = require( 'vue' );
const { CdxButton } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );

module.exports = exports = defineComponent( {
	name: 'PatrolGreet',
	components: { CdxButton },
	props: {
		user: { type: String, required: true },
		// The revision to thank for: the newest one being looked at.
		revid: { type: Number, default: 0 },
		// api.editorInfo's answer. The welcome is offered only once it's here.
		editor: { type: Object, default: null }
	},
	data: function () {
		return { thanks: api.isThanked( this.revid ) ? 'done' : '', welcome: '', already: false, error: '' };
	},
	computed: {
		mine: function () { return this.user === api.me(); },
		canThank: function () {
			return !!this.revid && !this.mine && !( this.editor && this.editor.anon );
		},
		showWelcome: function () {
			return !this.mine && !!( this.editor && this.editor.needsWelcome );
		},
		talkUrl: function () { return mw.util.getUrl( 'User talk:' + this.user ); }
	},
	beforeUnmount: function () {
		this.gone = true;
	},
	methods: {
		// Patrolling moves to the next run, which may be before the wiki answers:
		// a failure then has nowhere to show but a notification.
		failed: function ( words ) {
			this.error = words;
			if ( this.gone ) {
				mw.notify( words, { type: 'error' } );
			}
		},
		sendThanks: function () {
			const self = this;
			this.thanks = 'busy';
			this.error = '';
			api.thank( this.revid ).then( function () {
				self.thanks = 'done';
			}, function ( e ) {
				self.thanks = '';
				self.failed( 'Couldn\'t thank ' + self.user + ': ' + e.message );
			} );
		},
		sendWelcome: function () {
			const self = this;
			this.welcome = 'busy';
			this.error = '';
			api.postWelcome( this.user ).then( function ( posted ) {
				self.already = !posted;
				self.welcome = 'done';
			}, function ( e ) {
				self.welcome = '';
				self.failed( 'Couldn\'t welcome ' + self.user + ': ' + e.message );
			} );
		}
	}
} );
</script>
