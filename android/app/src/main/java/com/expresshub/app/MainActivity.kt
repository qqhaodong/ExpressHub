package com.expresshub.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.expresshub.app.ui.ExpressRoot

class MainActivity : ComponentActivity() {
    private val model: HubModel by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { ExpressRoot(model, intent.getStringExtra("open")) }
    }
    override fun onStart() {
        super.onStart()
        model.foreground()
    }
}
